#!/system/bin/sh
MODDIR=$(dirname "$0")
# the manager can run this twice in one boot; /dev is empty again after a reboot
mkdir /dev/poxa_service 2>/dev/null || exit 0
sh "$MODDIR/freeze.sh" boot
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
sh "$MODDIR/apply.sh"
setsid nohup sh "$MODDIR/apps.sh" >/dev/null 2>&1 &
