# sourced by the other scripts
D=/data/adb/poxa
CONF=$D/settings
P=/sys/module/poxa/parameters
KEYS="profile gpu_oc ps_mode ps_fixed_near ps_fixed_far ps_near_margin ps_far_margin ps_floor chg_ext force_18w freeze_log erofs_kthread bat_throttle bat_heavy"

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
freeze_log=0
erofs_kthread=0
bat_throttle=1
bat_heavy=0
EOT
}

# 20% or less and not charging; read, not cat: apps.sh asks every 2 s
B=${BAT:-/sys/class/power_supply/battery}
low_bat() {
	read -r cap < "$B/capacity" && read -r st < "$B/status" || return 1
	case "$st" in Charging|Full) return 1 ;; esac
	[ "${cap:-100}" -le 20 ]
} 2>/dev/null

# EROFS threads were on when the phone froze: off again, and say so in the manager
erofs_off() {
	[ "$(get erofs_kthread)" = 1 ] || return 0
	sed -i 's/^erofs_kthread=.*/erofs_kthread=0/' "$CONF"
	echo "$(date '+%F %T') EROFS threads turned off: the phone froze or was forced to restart while they were on" >> "$D/failsafe"
}
