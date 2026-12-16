#!/bin/sh
# Builds ../tether.dex from Tether.java.
# Needs: JDK (any 8+) or Eclipse compiler (ecj.jar), and r8 (D8) from Google Maven.
# The android.os stubs are compile-time only; they never end up in the dex —
# the real classes resolve from the device boot classpath at runtime.
set -e
cd "$(dirname "$0")"

ECJ_VER=3.47.0
R8_VER=8.5.35
R8="r8-$R8_VER.jar"
ECJ="ecj-$ECJ_VER.jar"

if [ ! -f "$R8" ]; then
    curl -sSfLo "$R8" "https://dl.google.com/android/maven2/com/android/tools/r8/$R8_VER/$R8"
fi
if [ ! -f "$ECJ" ]; then
    curl -sSfLo "$ECJ" "https://repo1.maven.org/maven2/org/eclipse/jdt/ecj/$ECJ_VER/$ECJ"
fi

rm -rf build
mkdir -p build/stubs build/cls

if command -v javac >/dev/null 2>&1; then
    javac -d build/stubs stubs/android/os/*.java
    javac --release 8 -cp build/stubs -d build/cls Tether.java
else
    echo "javac not found, using ecj" >&2
    java -jar "$ECJ" -source 1.8 -target 1.8 -noExit \
        -d build/stubs stubs/android/os/*.java
    java -jar "$ECJ" -source 1.8 -target 1.8 -noExit \
        -cp build/stubs -d build/cls Tether.java
fi

java -cp "$R8" com.android.tools.r8.D8 --min-api 30 --output build build/cls/org/ethauto/tether/*.class
cp build/classes.dex ../tether.dex
echo "wrote ../tether.dex ($(wc -c < ../tether.dex) bytes)"