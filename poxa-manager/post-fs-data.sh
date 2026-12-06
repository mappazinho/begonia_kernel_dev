#!/system/bin/sh
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"
defaults
# the last boot with the GPU OC on died within 2 minutes: turn it off
if [ -f "$D/oc_trial" ]; then
	sed -i 's/^gpu_oc=.*/gpu_oc=0/' "$CONF"
	rm -f "$D/oc_trial"
	echo "$(date '+%F %T') GPU OC turned off: the phone restarted within 2 minutes of enabling it" > "$D/failsafe"
fi
