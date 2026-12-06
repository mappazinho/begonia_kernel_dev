# sourced by the other scripts
D=/data/adb/poxa
CONF=$D/settings
P=/sys/module/poxa/parameters
KEYS="gpu_oc ps_mode ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin aal_idle_skip"

get() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -n 1; }

aal_param() {
	for f in /sys/module/*/parameters/aal_idle_skip; do
		[ -e "$f" ] && { echo "$f"; return; }
	done
}

defaults() {
	mkdir -p "$D"
	[ -f "$CONF" ] && return
	cat > "$CONF" <<EOF
gpu_oc=0
ps_mode=0
ps_fixed_near=160
ps_fixed_far=148
ps_near_margin=25
ps_far_margin=12
aal_idle_skip=1
EOF
}
