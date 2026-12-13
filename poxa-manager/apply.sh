#!/system/bin/sh
# Writes the saved settings to the kernel. Safe to run any time. Prints "ok|fail|bad <key>" per switch.
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"
defaults

put() {
	echo "$2" > "$1" 2>/dev/null && echo "ok $3" || echo "fail $3"
}

setp() {
	case "$2" in ''|*[!0-9]*) echo "bad $1"; return ;; esac
	[ -e "$P/$1" ] && put "$P/$1" "$2" "$1"
}

for k in ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin ps_mode; do
	setp $k "$(get $k)"
done

# settings files from before these existed mean off
for k in chg_ext force_18w; do
	v=$(get $k)
	setp $k "${v:-0}"
done

# profile 0 battery, 1 balanced (the ROM's own values), 2 performance
STOCK=/dev/poxa_stock	# values from before a profile, gone at reboot
PPM=/proc/ppm/policy/hard_userlimit_max_cpu_freq
FREQ=/sys/devices/system/cpu/cpufreq
pfail=0
tune() {
	[ -e "$1" ] || return
	echo "$1 $(cat "$1")" >> $STOCK
	echo "$2" > "$1" 2>/dev/null || pfail=1
}
if [ -f $STOCK ]; then
	# backwards: a cpuset can only grow after its parent did
	tac $STOCK | while read -r f v; do echo "$v" > "$f"; done 2>/dev/null
	echo "0 -1" > $PPM; echo "1 -1" > $PPM
	rm -f $STOCK
fi
case "$(get profile)" in
0)
	: > $STOCK
	echo "0 1618000" > $PPM && echo "1 1670000" > $PPM || pfail=1
	# 648 MHz, needs a kernel with the switch
	[ -e $P/gpu_save ] && tune $P/gpu_save 1 || pfail=1
	# cores 0-5 are little: the app on screen keeps one big core, the rest get none
	tune /dev/cpuset/top-app/boost/cpus 6
	tune /dev/cpuset/top-app/cpus 0-6
	for g in foreground/boost foreground foreground_window; do tune /dev/cpuset/$g/cpus 0-5; done
	tune /dev/stune/top-app/schedtune.util.max 600
	;;
2)
	: > $STOCK
	for p in 0 6; do tune $FREQ/policy$p/scaling_governor performance; done
	;;
esac
[ $pfail = 0 ] && echo "ok profile" || echo "fail profile"

# a calibrated floor (0 = let the kernel learn it)
v=$(get ps_floor)
[ -n "$v" ] && [ "$v" != 0 ] && setp ps_floor "$v"

# GPU OC level 0/1/2 = 806/850/900 MHz; any step up starts a 2-minute trial, post-fs-data drops to stock if a boot dies in it
v=$(get gpu_oc)
if [ -e "$P/gpu_oc" ] && [ "$v" = 0 -o "$v" = 1 -o "$v" = 2 ]; then
	cur=$(cat "$P/gpu_oc")
	case "$cur" in Y) cur=1 ;; N) cur=0 ;; esac
	# an app's mode skips the trial once this level has passed one: a normal reboot soon after a game is no failure
	if [ "$v" -gt "${cur:-0}" ] && ! { [ -n "$OVR" ] && [ "$(cat "$D/oc_ok" 2>/dev/null || echo 0)" -ge "$v" ]; }; then
		echo $$ > "$D/oc_trial"
		setsid nohup sh -c "sleep 120; [ \"\$(cat $D/oc_trial)\" = $$ ] && rm -f $D/oc_trial && echo $v > $D/oc_ok" >/dev/null 2>&1 &
	elif [ "$v" -lt "${cur:-0}" ]; then
		rm -f "$D/oc_trial"
	fi
	put "$P/gpu_oc" "$v" gpu_oc
fi
exit 0
