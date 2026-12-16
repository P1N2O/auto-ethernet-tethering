# Auto Ethernet Tethering

Magisk / KernelSU module that automatically enables **Ethernet tethering** whenever an Ethernet port connects:

> If an Ethernet interface has link (carrier) **and** tethering is supported **and** it is not already tethered → enable it.

Use case: USB-C / OTG Ethernet adapter plugged into a phone or tablet, sharing the device's own connection (cellular / Wi-Fi) out the Ethernet port to a PC, router WAN, glasses, etc. automatically, at boot or on plug-in, with no screen interaction.

---

## How it works

`service.sh` runs as a Magisk service daemon:

1. **Watches** via a lightweight poll loop — reads only a few sysfs files (`/sys/class/net/eth*/carrier`) while idle, so it costs ~nothing until something is plugged in. No netlink/logcat watchers.
2. **Detects "connected"** — any `eth*` interface with `carrier = 1` (link up).
3. **Detects "already tethered"** — `dumpsys tethering` shows `ethX - Tethered`/`TetheredState`. If present, it does nothing.
4. **Enables** — `tether.dex` runs under `app_process` as root and calls the framework's `ITetheringConnector.startTethering(TETHERING_ETHERNET)` binder directly:
   - `TetheringRequestParcel{ tetheringType=5 /*ETHERNET*/, exemptFromEntitlementCheck=true, showProvisioningUi=false, connectivityScope=1 }`
   - uid 0 (root) passes the tethering service's permission checks.
   - Source: [`tether/Tether.java`](tether/Tether.java). If the start is async or not confirmed yet, the daemon re-checks after a few seconds and retries.

5. **Recovers** — retries up to `MAX_ATTEMPTS` per plug-in cycle, verifies success via `dumpsys`, resets the retry budget when the cable flaps, and backs off (slow poll) when the device simply refuses — it does not hammer a permanently unsupported setup.

Tethering also stops itself when the interface is removed (framework `EthernetCallback.onUnavailable`), so no stop logic is needed.

## Requirements

- Root: Magisk or KernelSU
- A ROM whose Ethernet stack supports tethered mode (hands the port over via `EthernetManager.requestTetheredInterface`). Most ROMs do for USB Ethernet; if yours does not, the start is refused — see [troubleshooting](#troubleshooting), that is "not possible", and the module correctly backs off.

## Install

1. Build the zip ([below](#build)) or prebuilt zip from releases.
2. Magisk app → **Modules → Install from storage** → pick the zip.
3. Reboot.

### Troubleshooting — log says `result=N`

| result                   | meaning                          | action                                                                                |
| ------------------------ | -------------------------------- | ------------------------------------------------------------------------------------- |
| `0`                      | no error, start accepted         | nothing — state check confirms                                                        |
| `3`                      | unsupported type                 | ROM/stack refuses Ethernet tethering — nothing to do                                  |
| `4`                      | unavailable iface                | Ethernet stack hasn't handed the port over yet; it may retry on the next cycle        |
| `14` / `15`              | permission denied                | caller (root) not treated as privileged on this ROM — unusual                         |
| `18`                     | unknown type                     | wrong dex constant — rebuild after `Tether.java` audit                                |
| `-1`                     | result timeout (no reply in 5 s) | async listener did not answer; rely on the `dumpsys` re-check — may still have worked |
| `no 'tethering' service` | Android < 11                     | unsupported, module idles                                                             |

If it never activates: `dumpsys tethering` manually after plugging in, and check whether the toggle in **Settings → … → Ethernet tethering** works at all. The module cannot enable what the ROM doesn't support.

## Configuration

Tunables at the top of `service.sh` (edit the file in `/data/adb/modules/auto_eth_tether/service.sh` on-device):

| variable       | default                               | meaning                                             |
| -------------- | ------------------------------------- | --------------------------------------------------- |
| `LOGFILE`      | `/data/local/tmp/auto_eth_tether.log` | log path (rotated to last 100 lines)                |
| `PIDFILE`      | `/dev/.auto_eth_tether.pid`           | duplicate-daemon guard                              |
| `SYS_NET_DIR`  | `/sys/class/net`                      | interface directory                                 |
| `CARRIER_FILE` | `carrier`                             | sysfs link-state attribute                          |
| `POLL_IDLE`    | `4` s                                 | poll interval while no Ethernet is connected        |
| `POLL_TRY`     | `3` s                                 | wait after a start attempt before re-checking       |
| `MAX_ATTEMPTS` | `4`                                   | start attempts per plug-in cycle before backing off |
| `BACKOFF`      | `30` s                                | slow-poll interval while backed off                 |
| `BOOT_SLEEP`   | `5` s                                 | settle time after boot completes                    |

## Build

```sh
sh pack.sh
```

Produces `AutoEthernetTethering-<version>.zip` in the repo root (version from `module.prop`).

- Rebuilds `tether.dex` only when `tether/Tether.java` changed; otherwise just zips.
- Requirements: `sh`, `python3`; `java` (JRE is enough) the first time the dex is built.
- First build downloads `ecj` and `r8` jars into `tether/` (needs network); afterwards builds fully offline. With a real JDK installed, `tether/build.sh` uses `javac` instead of the Eclipse compiler automatically.
- Bump the version before distributing: `version=v1.2.0`, `versionCode=102` in `module.prop` — the zip name follows.

## Release (GitHub Actions)

[`.github/workflows/pack-release.yml`](.github/workflows/pack-release.yml) runs the pack and creates a GitHub release on every push to `main`/`master` **where `version=` in `module.prop` changed** — tag = version, asset = the zip. To release without a version change, run it manually: **Actions → Pack & Release → Run workflow**.

CI always rebuilds `tether.dex` (it is gitignored), so the workflow provisions Java 17; the first dex build inside CI downloads the `ecj`/`r8` jars automatically.

## Repository layout

```
module.prop          id / name / version
customize.sh         install-time (perms, SKIPMOUNT)
service.sh           late_start daemon (poll + enable)
uninstall.sh         stops daemon, removes files
pack.sh              build + zip for distribution
tether.dex           built artifact (regenerated by pack.sh)
tether/
  Tether.java        dex source — binder call to ITetheringConnector
  build.sh           compiles the dex (ecj/d8 or javac)
  stubs/             compile-only android.os stubs
```

## License

MIT License — see [`LICENSE`](LICENSE).
