# SPDX-License-Identifier: GPL-2.0

[ "$ARCH" = arm64 ] || abort "! arm64 only"

# the new kernel may be flashed but not running yet, so this is no error
kernel=$(cat "$MODPATH/kernel.release")
if [ "$(uname -r)" != "$kernel" ]; then
	ui_print "- Running kernel: $(uname -r)"
	ui_print "- Nothing is loaded until this one runs:"
	ui_print "  $kernel"
fi
