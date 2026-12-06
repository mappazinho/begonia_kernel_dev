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

# settings files from before chg_ext existed mean off
v=$(get chg_ext)
setp chg_ext "${v:-0}"

# a calibrated floor (0 = let the kernel learn it)
v=$(get ps_floor)
[ -n "$v" ] && [ "$v" != 0 ] && setp ps_floor "$v"

# GPU OC level 0/1/2 = 806/850/900 MHz; any step up starts a 2-minute trial, post-fs-data drops to stock if a boot dies in it
v=$(get gpu_oc)
if [ -e "$P/gpu_oc" ] && [ "$v" = 0 -o "$v" = 1 -o "$v" = 2 ]; then
	cur=$(cat "$P/gpu_oc")
	case "$cur" in Y) cur=1 ;; N) cur=0 ;; esac
	if [ "$v" -gt "${cur:-0}" ]; then
		touch "$D/oc_trial"
		setsid nohup sh -c "sleep 120; rm -f $D/oc_trial" >/dev/null 2>&1 &
	fi
	put "$P/gpu_oc" "$v" gpu_oc
fi
exit 0
