# sourced by the other scripts
D=/data/adb/poxa
CONF=$D/settings
P=/sys/module/poxa/parameters
KEYS="profile gpu_oc ps_mode ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin ps_floor chg_ext force_18w"

# OVR: an app's own "key=value ..." from apps.sh, goes before the settings file
get() {
	case " $OVR " in
	*" $1="*) set -- "${OVR##*$1=}"; echo "${1%% *}" ;;
	*) sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -n 1 ;;
	esac
}

defaults() {
	mkdir -p "$D"
	[ -f "$CONF" ] && return
	cat > "$CONF" <<EOT
profile=1
gpu_oc=0
ps_mode=0
ps_fixed_near=160
ps_fixed_far=148
ps_near_margin=25
ps_far_margin=12
ps_floor=0
chg_ext=0
force_18w=0
EOT
}
