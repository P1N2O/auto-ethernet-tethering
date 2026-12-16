#!/system/bin/sh
# Stop the daemon if it is still running, then remove its files.
P=/dev/.auto_eth_tether.pid
if [ -f "$P" ]; then
  pid=$(cat "$P" 2>/dev/null)
  [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null
  rm -f "$P"
fi
rm -f /data/local/tmp/auto_eth_tether.log