#!/system/bin/sh
# Auto Ethernet Tethering — late_start Magisk service daemon.
#
# Watches for an Ethernet port (USB Ethernet adapter etc.) that is connected
# and not yet tethered, and enables Ethernet tethering through the framework's
# tethering service. tether.dex drives ITetheringConnector.startTethering(TETHERING_ETHERNET)
# via a root binder call (see tether/Tether.java, rebuild with tether/build.sh).
#
# Pure polling, no netlink/logcat watchers: the idle loop only reads a few
# sysfs files, so it costs nothing while no Ethernet is connected.

# Tunables (env overridable for testing / custom setups).
: "${LOGFILE:=/data/local/tmp/auto_eth_tether.log}"
: "${PIDFILE:=/dev/.auto_eth_tether.pid}"
DEX=${0%/*}/tether.dex
: "${SYS_NET_DIR:=/sys/class/net}"      # where net interfaces live
: "${CARRIER_FILE:=carrier}"            # sysfs attr for link state
: "${POLL_IDLE:=4}"                     # seconds between checks, no ethernet
: "${POLL_TRY:=3}"                      # seconds after a start attempt before re-check
: "${MAX_ATTEMPTS:=4}"                  # start attempts per plug-in cycle
: "${BACKOFF:=30}"                      # slow poll while attempts exhausted
: "${BOOT_SLEEP:=5}"                    # settle time after boot completes

log_msg() {
  line="$(date '+%Y-%m-%d %H:%M:%S') - $1"
  echo "$line" >> "$LOGFILE"
  # keep the log bounded
  if [ "$(wc -l < "$LOGFILE" 2>/dev/null || echo 0)" -gt 200 ]; then
    tail -n 100 "$LOGFILE" > "${LOGFILE}.tmp" && mv "${LOGFILE}.tmp" "$LOGFILE"
  fi
}

# Prevent a duplicate daemon from the same module.
if [ -f "$PIDFILE" ] && [ -d "/proc/$(cat "$PIDFILE" 2>/dev/null)" ]; then
  exit 0
fi
echo $$ > "$PIDFILE"

# Wait for the Android framework: dumpsys and the tethering service need it.
until [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; do
  sleep 3
done
sleep "$BOOT_SLEEP"
log_msg "daemon started (pid $$)"

# Ports that are live-tethered right now (any eth interface).
is_eth_tethered() {
  dumpsys tethering 2>/dev/null | grep -qE 'eth[0-9]+ - (Tethered|TetheredState)'
}

# Names of eth interfaces with carrier (cable connected, link up).
carrier_eth_ifaces() {
  for d in "$SYS_NET_DIR"/eth*; do
    [ -e "$d" ] || continue
    [ "$(cat "$d/$CARRIER_FILE" 2>/dev/null)" = "1" ] && basename "$d"
  done
}

STARTED_AT=""
ATTEMPTS=0

while :; do
  ifaces="$(carrier_eth_ifaces)"

  if [ -z "$ifaces" ]; then
    # Nothing plugged in: forget retry state, idle-cheap.
    ATTEMPTS=0
    sleep "$POLL_IDLE"
    continue
  fi

  if is_eth_tethered; then
    # Already serving: no-op until the link goes away.
    ATTEMPTS=0
    sleep "$POLL_IDLE"
    continue
  fi

  if [ "$ATTEMPTS" -ge "$MAX_ATTEMPTS" ]; then
    # Gave up after repeated starts that never came up (tethering not
    # supported on this device, or the stack refused). Slow-poll and wait
    # for a fresh plug-in to reset the counter.
    log_msg "ethernet present on $ifaces but tethering never activated after $MAX_ATTEMPTS attempts; backing off ${BACKOFF}s"
    sleep "$BACKOFF"
    continue
  fi

  ATTEMPTS=$((ATTEMPTS + 1))
  # Reset the retry budget when a new link flap starts.
  if [ "$STARTED_AT" != "$ifaces" ]; then
    STARTED_AT="$ifaces"
    ATTEMPTS=1
  fi

  out=$(CLASSPATH="$DEX" app_process / org.ethauto.tether.Tether start 2>&1 | tail -n 1)
  log_msg "attempt $ATTEMPTS/$MAX_ATTEMPTS on $ifaces: $out"

  sleep "$POLL_TRY"
  if is_eth_tethered; then
    log_msg "ethernet tethering active on $ifaces"
    ATTEMPTS=0
  fi
done