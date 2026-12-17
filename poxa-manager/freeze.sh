#!/system/bin/sh
# Freeze recorder. boot: report the last boot if it ended badly, then record. live: report from the running log.
# export: copy the reports to Download. list: one line per report for the WebUI.
MODDIR=$(dirname "$0")
. "$MODDIR/common.sh"
F=$D/freeze
BIN=$MODDIR/bin/freezelog
OUT=${OUT:-/sdcard/Download}

start() {
	mkdir -p "$F"
	pidof freezelog >/dev/null || setsid "$BIN" "$F" "$MODDIR/freeze.sh" </dev/null >/dev/null 2>&1 &
}

# pack <what> <folder with the logs>
pack() {
	last=$(cat "$2/old.log" "$2/cur.log" 2>/dev/null | grep '^S ' | tail -n 1)
	v=$(echo "$last" | sed -n 's/.* v=\([0-9]*\).*/\1/p')
	c=$(echo "$last" | sed -n 's/.* cap=\([0-9]*\).*/\1/p')
	# when the last line was saved, not when the phone came back
	t=$(stat -c %Y "$2/cur.log" 2>/dev/null || date +%s)
	W=$F/pack.$$
	mkdir -p "$W"
	{
		echo "what=$1"
		echo "last=$last"
		echo "bootreason=$(getprop ro.boot.bootreason) history=$(getprop persist.sys.boot.reason.history | tr '\n' ' ')"
		echo "rom=$(getprop ro.build.display.id) device=$(getprop ro.product.device)"
		cat /proc/version
		B=/sys/class/power_supply/battery
		for f in cycle_count charge_full charge_full_design health; do echo "$f=$(cat $B/$f 2>/dev/null)"; done
		cat "$CONF"
	} > "$W/summary.txt"
	cat "$2/old.log" "$2/cur.log" > "$W/log.txt" 2>/dev/null
	[ "$1" = freeze ] || [ "$1" = ui ] || cat /proc/last_kmsg > "$W/last_kmsg.txt" 2>/dev/null
	n=$t-$1-${c:-x}-${v:-x}
	tar -C "$W" -czf "$F/$n.part" . && mv "$F/$n.part" "$F/$n.tar.gz"
	rm -rf "$W"
	# keep the 5 newest
	ls "$F" | grep 'tar.gz$' | sort -rn | tail -n +6 | while read -r o; do rm -f "$F/$o"; done
}

case "$1" in
boot)
	rm -rf "$F"/pack.* "$F"/*.part
	rm -rf "$F/prev"
	if [ -f "$F/cur.log" ] || [ -f "$F/old.log" ]; then
		mkdir -p "$F/prev"
		mv "$F/cur.log" "$F/old.log" "$F/prev/" 2>/dev/null
	fi
	[ "$(get freeze_log)" = 1 ] && start
	[ -d "$F/prev" ] || exit 0
	# init's own line as a second sign, in case the phone went down before the recorder noticed
	if ! cat "$F/prev/old.log" "$F/prev/cur.log" 2>/dev/null | tail -n 400 | grep -qE '^# normal shutdown|init: (Reboot start|Got shutdown_command|Received sys.powerctl)'; then
		case "$(getprop ro.boot.bootreason)" in
		*longkey*|PowerKey|powerkey) w=forced ;;
		*panic*) w=crash ;;
		*[Ww]atchdog*) w=hang ;;
		*) w=off ;;
		esac
		pack $w "$F/prev"
	fi
	rm -rf "$F/prev"
	;;
live)
	pack "$2" "$F"
	[ "$2" = freeze ] && erofs_off
	;;
apply)
	if [ "$(get freeze_log)" = 1 ]; then
		start
	elif pidof freezelog >/dev/null; then
		pkill -x freezelog
		rm -f "$F/cur.log" "$F/old.log"
	fi
	;;
list)
	ls "$F" 2>/dev/null | sed -n 's/\.tar\.gz$//p' | sort -rn
	;;
export)
	n=0
	for f in "$F"/*.tar.gz; do
		[ -f "$f" ] || continue
		b=$(basename "$f" .tar.gz)
		t=${b%%-*}
		w=${b#*-}
		# the time goes first, so a file manager sorts them
		cp "$f" "$OUT/PoxaSuzaku-freeze-$(date -d @$t +%Y%m%d-%H%M%S)-${w%%-*}.tar.gz" || exit 1
		n=$((n + 1))
	done
	echo "copied $n"
	;;
clear)
	rm -f "$F"/*.tar.gz
	;;
esac
