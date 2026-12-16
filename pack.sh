#!/bin/sh
# Builds the flashable Magisk module zip: Auto-Ethernet-Tethering-<version>.zip
#
#   sh pack.sh
#
# Rebuilds tether.dex only when the Java source changed; needs network the
# first time (downloads ecj + r8 jars into tether/), then works offline.
# Needs: sh, python3, java (JRE) the first time the dex is built.
set -e
cd "$(dirname "$0")"

if [ ! -f tether.dex ] || [ tether/Tether.java -nt tether.dex ]; then
    sh tether/build.sh
fi

VER=$(sed -n 's/^version=//p' module.prop | head -1)
NAME="Auto-Ethernet-Tethering-$VER.zip"

python3 - "$NAME" <<'EOF'
import sys, zipfile
name = sys.argv[1]
files = ["module.prop", "customize.sh", "service.sh", "uninstall.sh", "tether.dex"]
with zipfile.ZipFile(name, "w", zipfile.ZIP_DEFLATED) as z:
    for f in files:
        z.write(f, f)
        print(f"  {f:14} {z.getinfo(f).file_size:6} bytes")
print(f"wrote {name}")
EOF