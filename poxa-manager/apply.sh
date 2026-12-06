#!/system/bin/sh
# Writes the saved settings to the kernel. Safe to run any time.
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"
defaults

setp() {
	case "$2" in ''|*[!0-9]*) return ;; esac
	[ -w "$P/$1" ] && echo "$2" > "$P/$1"
}

for k in ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin ps_mode; do
	setp $k "$(get $k)"
done

a=$(aal_param)
v=$(get aal_idle_skip)
[ -n "$a" ] && [ "$v" = 0 -o "$v" = 1 ] && echo "$v" > "$a"

# GPU OC: a trial marker lives for 2 minutes; post-fs-data turns OC off if a boot dies with it
v=$(get gpu_oc)
if [ -w "$P/gpu_oc" ] && [ "$v" = 0 -o "$v" = 1 ]; then
	cur=$(cat "$P/gpu_oc")
	if [ "$v" = 1 ] && [ "$cur" != Y ]; then
		touch "$D/oc_trial"
		nohup sh -c "sleep 120; rm -f $D/oc_trial" >/dev/null 2>&1 &
	fi
	echo "$v" > "$P/gpu_oc"
fi
exit 0
