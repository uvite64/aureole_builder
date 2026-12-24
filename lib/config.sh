# SPDX-License-Identifier: GPL-2.0
#
# Settings from config.env, the environment or a prompt.

ask_choice() {
	local variable=$1 prompt=$2 PS3="> "

	shift 2
	echo "$prompt"
	select answer in "$@"; do
		[ -n "$answer" ] && break
	done
	printf -v "$variable" '%s' "$answer"
}

config_load() {
	[ ! -f "$ROOT/config.env" ] || . "$ROOT/config.env"

	KERNEL_REPO=${KERNEL_REPO:-https://github.com/uvite64/aureole}
	KERNEL_BRANCH=${KERNEL_BRANCH:-aureole_oplus}
	KERNEL_DIR=${KERNEL_DIR:-$ROOT/kernel}
	KERNEL_REF=origin/$KERNEL_BRANCH
	ANYKERNEL_REPO=${ANYKERNEL_REPO:-https://github.com/uvite64/AnyKernel3}
	SUSFS_DIR=${SUSFS_DIR:-}
	RELEASE_DIR=$ROOT/release
	LOG_FILE=$ROOT/build.log
	CURRENT_STAGE=

	if [ -t 0 ]; then
		[ -n "${LTO:-}" ] || ask_choice LTO "LTO:" thin full
		[ -n "${CODENAME:-}" ] || read -rp "Codename: " CODENAME
		[ -n "${CLEAN:-}" ] || read -rp "Clean build? [y/N] " CLEAN
	fi
	LTO=${LTO:-thin}
	CLEAN=${CLEAN:-n}
	CODENAME=${CODENAME:-}
	RELEASE_TYPE=${RELEASE_TYPE:-weekly}
	[[ $LTO == full || $LTO == thin ]] || die "LTO must be full or thin"
	[[ $CODENAME =~ ^[A-Za-z0-9._-]{1,14}$ ]] || die "CODENAME must be 1-14 of [A-Za-z0-9._-]"
	[[ $RELEASE_TYPE == stable || $RELEASE_TYPE == weekly ]] ||
		die "RELEASE_TYPE must be stable or weekly"
	telegram_validate

	VARIANTS=(Vanilla)
	if [ -n "$SUSFS_DIR" ]; then
		ls "$SUSFS_DIR"/*.patch >/dev/null 2>&1 || die "no patches in $SUSFS_DIR"
		VARIANTS=(SUSFS Vanilla)
	fi

	BUILD_TIMESTAMP=$(jakarta_date '+%a %b %-d %H:%M:%S %Z %Y')
}
