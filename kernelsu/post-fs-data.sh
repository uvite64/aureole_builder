#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Load the scheduler drivers after the vendor modules and before zygote.

MODDIR=${0%/*}
LOG=$MODDIR/load.log
FLAG=$MODDIR/booting

log() {
	echo "$(cut -d' ' -f1 /proc/uptime) $*" >> "$LOG"
}

ready() {
	[ "$(getprop vendor.all.modules.ready)" = 1 ]
}

load() {
	while read -r module; do
		if out=$(insmod "$MODDIR/modules/$module.ko" 2>&1); then
			log "$module: loaded"
		else
			# the next ones depend on it
			log "$module: failed: $out"
			return
		fi
	done < "$MODDIR/modules.load"
}

# wait for the vendor modules, the MediaTek scheduler has to come first
wait_and_load() {
	i=0
	while ! ready; do
		i=$((i + 1))
		[ "$i" -le "$1" ] || return 1
		sleep 1
	done
	load
}

uname -r > "$LOG"

# service.sh removes the flag once the system is up
if [ -f "$FLAG" ]; then
	rm -f "$FLAG"
	touch "$MODDIR/disable"
	log "the last boot did not finish, module disabled"
	exit 0
fi

# the drivers are from the same build as the kernel
kernel=$(cat "$MODDIR/kernel.release")
if [ "$(uname -r)" != "$kernel" ]; then
	log "nothing loaded, the drivers are for $kernel"
	exit 0
fi

touch "$FLAG"
sync

# do not hold up the boot for too long
if ! wait_and_load 7; then
	log "the vendor modules take long, waiting in the background"
	(wait_and_load 60 || log "the vendor modules are not ready, nothing loaded") &
fi
