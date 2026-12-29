#!/system/bin/sh
# Uninstall: stop capture and Wi-Fi automation, restore ADB/logcat.
# NEMESIS stops the service before this hook, so ndevd.sh restore does the cleanup itself.
sh ./svc/ndevd.sh restore
exit 0
