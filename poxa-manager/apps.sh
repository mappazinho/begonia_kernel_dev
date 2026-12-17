#!/system/bin/sh
# Applies an app's own settings while it is on screen, and the low battery slowdown. Started by service.sh, runs until reboot.
# $D/apps holds one app per line: <package> key=value ...
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"

# the rule of the app on screen: only it has oom_score_adj 0 in the top-app group
find_rule() {
	rule=
	while read -r pid; do
		read -r adj < "/proc/$pid/oom_score_adj" || continue
		[ "$adj" = 0 ] || continue
		read -r name < "/proc/$pid/cmdline"
		while read -r pkg keys; do
			[ "$pkg" = "${name%%:*}" ] && rule="$pkg $keys" && return
		done < "$D/apps"
	done < "${TOP:-/dev/cpuset/top-app/cgroup.procs}"
} 2>/dev/null

# wait with the shell's own read: starting sleep every time cost 10x the check itself
rm -f "$D/wait"
mkfifo "$D/wait" && exec 3<>"$D/wait"
pause() { if [ -p "$D/wait" ]; then read -r -t 2 _ <&3; else sleep 2; fi; }

cur=
away=0
low_bat; was=$?
while :; do
	if [ -s "$D/apps" ]; then find_rule; else rule=; fi
	# the shade or a permission window hides the app for a moment: wait 3 checks before going back
	if [ -z "$rule" ] && [ -n "$cur" ] && [ $away -lt 2 ]; then
		away=$((away + 1))
		rule=$cur
	else
		away=0
	fi
	low_bat; low=$?
	if [ "$rule" != "$cur" ] || [ $low != $was ]; then
		cur=$rule
		was=$low
		AUTO=1 OVR="${cur#* }" sh "$MODDIR/apply.sh" >/dev/null
	fi
	pause
done
