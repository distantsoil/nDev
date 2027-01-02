#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Uninstall: stop capture and Wi-Fi automation, restore ADB/logcat.
# NEMESIS stops the service before this hook, so ndevd.sh restore does the cleanup itself.
# NEMESIS runs this hook on an update too, with the incoming version already unpacked in its
# stage folder: then the settings and what they switched on stay for the new version.
# shortcut: a stage folder left by an interrupted install makes one uninstall keep them too;
# switch to a NEMESIS update flag if the core ever passes one to hooks.
mode=
for s in ${NDEV_STAGE:-/data/nemesis/stage/ndev /data/local/tmp/nemesis/stage/ndev}; do
    [ ! -d "$s" ] || mode=update
done
sh ./svc/ndevd.sh restore $mode
exit 0
