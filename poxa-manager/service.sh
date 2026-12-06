#!/system/bin/sh
MODDIR=$(dirname "$0")
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
sh "$MODDIR/apply.sh"
