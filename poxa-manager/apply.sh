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

# bootguard's file shows post-fs-data whether the phone went down cleanly
v=$(get erofs_kthread)
if [ ! -e $P/erofs_kthread ]; then
	:
elif [ "$v" = 1 ]; then
	if [ ! -f "$D/erofs_on" ] || ! pidof bootguard >/dev/null; then
		echo 1 > "$D/erofs_on"; sync "$D/erofs_on"
		setsid "$MODDIR/bin/bootguard" "$D/erofs_on" </dev/null >/dev/null 2>&1 &
	fi
	setp erofs_kthread 1
else
	setp erofs_kthread 0
	pkill -x bootguard
	rm -f "$D/erofs_on"
fi

# 20% or less: stock GPU speed, slower CPU; heavy = battery mode
LOW=${LOWF:-/dev/poxa_low}	# the manager shows it
prof=$(get profile)
rm -f $LOW
if [ "$(get bat_throttle)" != 0 ] && low_bat; then
	: > $LOW
	[ "$(get bat_heavy)" = 1 ] && prof=0
	[ "$prof" = 0 ] || prof=low
fi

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
case "$prof" in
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
low)
	: > $STOCK
	echo "0 1800000" > $PPM && echo "1 1796000" > $PPM || pfail=1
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
[ -e $LOW ] && v=0
if [ -e "$P/gpu_oc" ] && [ "$v" = 0 -o "$v" = 1 -o "$v" = 2 ]; then
	cur=$(cat "$P/gpu_oc")
	case "$cur" in Y) cur=1 ;; N) cur=0 ;; esac
	# apps.sh skips the trial once this level has passed one: a normal reboot soon after a game is no failure
	if [ "$v" -gt "${cur:-0}" ] && ! { [ -n "$AUTO" ] && [ "$(cat "$D/oc_ok" 2>/dev/null || echo 0)" -ge "$v" ]; }; then
		echo $$ > "$D/oc_trial"
		setsid nohup sh -c "sleep 120; [ \"\$(cat $D/oc_trial)\" = $$ ] && rm -f $D/oc_trial && echo $v > $D/oc_ok" >/dev/null 2>&1 &
	elif [ "$v" -lt "${cur:-0}" ]; then
		rm -f "$D/oc_trial"
	fi
	put "$P/gpu_oc" "$v" gpu_oc
fi
sh "$MODDIR/freeze.sh" apply
exit 0
