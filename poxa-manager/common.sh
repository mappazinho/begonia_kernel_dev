# sourced by the other scripts
D=/data/adb/poxa
CONF=$D/settings
P=/sys/module/poxa/parameters
KEYS="gpu_oc ps_mode ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin ps_floor chg_ext"

get() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -n 1; }

defaults() {
	mkdir -p "$D"
	[ -f "$CONF" ] && return
	cat > "$CONF" <<EOT
gpu_oc=0
ps_mode=0
ps_fixed_near=160
ps_fixed_far=148
ps_near_margin=25
ps_far_margin=12
ps_floor=0
chg_ext=0
EOT
}
