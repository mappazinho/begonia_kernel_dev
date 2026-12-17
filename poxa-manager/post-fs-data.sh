#!/system/bin/sh
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"
defaults
# the last boot with the GPU OC on died within 2 minutes: turn it off
if [ -f "$D/oc_trial" ]; then
	sed -i 's/^gpu_oc=.*/gpu_oc=0/' "$CONF"
	[ -f "$D/apps" ] && sed -i 's/ gpu_oc=[12]/ gpu_oc=0/' "$D/apps"
	rm -f "$D/oc_trial" "$D/oc_ok"
	echo "$(date '+%F %T') GPU overclock reset to stock 806 MHz: the phone restarted within 2 minutes of raising it" >> "$D/failsafe"
fi
# bootguard deletes this on a normal restart
if [ -f "$D/erofs_on" ]; then
	rm -f "$D/erofs_on"
	erofs_off
fi
