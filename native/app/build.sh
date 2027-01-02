#!/bin/bash
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Builds the nDev app into ../../app/nDev.apk (Android 4.4, API 19; no Gradle).
# Requirements: Android SDK build-tools + platform android-30 (or set ANDROID_HOME/PLATFORM),
# JDK 8+, zip, keytool. Set NDEV_KEYSTORE/NDEV_KEY_ALIAS/NDEV_KEY_PASS for a stable signing key;
# otherwise a local .ndev.keystore is generated next to this script and ignored by Git.
set -euo pipefail
cd "$(dirname "$0")"

SDK=${ANDROID_HOME:-${ANDROID_SDK:-}}
if [ -z "$SDK" ]; then
    for d in "$HOME/Android/Sdk" "$HOME/Library/Android/sdk" "/usr/lib/android-sdk" "/usr/local/lib/android/sdk"; do
        if [ -d "$d" ]; then SDK=$d; break; fi
    done
fi
[ -n "$SDK" ] || { echo "Android SDK not found; set ANDROID_HOME" >&2; exit 1; }

BT=${BUILD_TOOLS:-$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)}
[ -n "$BT" ] || { echo "Android build-tools not found in $SDK" >&2; exit 1; }

JAR=""
for p in "${PLATFORM:-android-30}" android-30 android-34 android-33 android-31 android-29; do
    if [ -f "$SDK/platforms/$p/android.jar" ]; then JAR="$SDK/platforms/$p/android.jar"; break; fi
done
if [ -z "$JAR" ]; then
    JAR=$(ls "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -1 || true)
fi
[ -n "$JAR" ] || { echo "Android platform jar not found in $SDK/platforms" >&2; exit 1; }

KEYSTORE=${NDEV_KEYSTORE:-$PWD/.ndev.keystore}
ALIAS=${NDEV_KEY_ALIAS:-ndev}
PASS=${NDEV_KEY_PASS:-ndevdev}
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -keystore "$KEYSTORE" -alias "$ALIAS" -keyalg RSA -keysize 2048 \
        -validity 10000 -storepass "$PASS" -keypass "$PASS" \
        -dname 'CN=nDev,O=NEMESIS,C=US' >/dev/null
fi
export NDEV_SIGN_PASS="$PASS"

V=$(grep '^package-version=' ../../NEMESIS.data | cut -d= -f2 | tr -d '\r')
[ -n "$V" ] || V=0.1.0

rm -rf out && mkdir -p out/gen out/classes out/dex ../../app

aapt() { "$BT/aapt" "$@"; }
d8() { java -cp "$BT/lib/d8.jar" com.android.tools.r8.D8 "$@"; }
zipalign() { "$BT/zipalign" "$@"; }
apksigner() { java -cp "$BT/lib/apksigner.jar" com.android.apksigner.ApkSignerTool "$@"; }

aapt package --version-name "$V" -f -M AndroidManifest.xml -S res -A assets -I "$JAR" \
    -F out/res.apk -J out/gen --custom-package com.nemesis.ndev

javac -encoding UTF-8 --release 8 -nowarn -Xlint:-options -cp "$JAR" -d out/classes \
    $(find out/gen src -name '*.java' | sort)

d8 --min-api 19 --lib "$JAR" --release --output out/dex \
    $(find out/classes -name '*.class' | sort)

cp out/res.apk out/unsigned.apk
PY=${PYTHON:-python3}
if ! command -v "$PY" >/dev/null 2>&1; then PY=python; fi
"$PY" -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "a"); z.write(sys.argv[2], "classes.dex"); z.close()' \
    out/unsigned.apk out/dex/classes.dex
zipalign -f 4 out/unsigned.apk out/aligned.apk
apksigner sign --ks "$KEYSTORE" --ks-key-alias "$ALIAS" \
    --ks-pass "pass:$PASS" --key-pass "pass:$PASS" \
    --min-sdk-version 19 --out ../../app/nDev.apk out/aligned.apk
rm -f ../../app/nDev.apk.idsig
echo "wrote $(cd ../../app && pwd)/nDev.apk ($(wc -c < ../../app/nDev.apk) bytes, version $V)"

mkdir -p out/wifi
javac --release 8 -nowarn -Xlint:-options -d out/wifi ../WifiBoot.java
d8 --min-api 19 --lib "$JAR" --release --output ../../bin/wifi-boot.jar out/wifi/*.class
