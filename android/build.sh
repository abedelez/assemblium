#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_JAR:?Set ANDROID_JAR to an Android 35 SDK jar}"
: "${RES_JAR:?Set RES_JAR to an Android 30 SDK jar}"
: "${R8_JAR:?Set R8_JAR to r8.jar}"
engine=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
out="$PWD/reader-unsigned.apk"
cp AndroidManifest.xml Main.java stage.py "$work/"
cd "$work"
mkdir assets classes
cp "$engine" assets/engine
echo 'a6e90fbd256e2d33cdd0fd1244bb0c679c17af570a329c53785574a9baee5408  assets/engine' | sha256sum -c -
cp "$PREFIX/etc/tls/cert.pem" assets/ca
python stage.py
/system/bin/linker64 "$PWD/lib/arm64-v8a/libengine.so" assets/engine --version
aapt2 link -I "$RES_JAR" --manifest AndroidManifest.xml -A assets -o app.apk
javac -source 8 -target 8 -cp "$ANDROID_JAR" -d classes Main.java
java -cp "$R8_JAR" com.android.tools.r8.D8 --min-api 30 --lib "$ANDROID_JAR" --output . classes/local/witcue/assemblium/*.class
zip -q app.apk classes.dex lib/arm64-v8a/*.so
zipalign -f 4 app.apk "$out"
echo "$out"
