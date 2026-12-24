# SPDX-License-Identifier: GPL-2.0
#
# AnyKernel3 packaging. Sets RELEASE_STRING, ZIP_FILE, MODULES_FILE and
# KERNELSU_FILE for the caller.

package() {
	local variant=$1 object_dir=$2 name image anykernel_dir

	RELEASE_STRING=$(cat "$object_dir/include/config/kernel.release")
	name=Aureole-$CODENAME-$variant-${RELEASE_STRING%%-*}-$(jakarta_date +%Y%m%d)
	image=$object_dir/arch/arm64/boot/Image.gz
	anykernel_dir=$object_dir/AnyKernel3

	rm -rf "$anykernel_dir"
	git clone -q --depth=1 "$ANYKERNEL_REPO" "$anykernel_dir"
	cp "$image" "$anykernel_dir/"
	# anykernel.sh reads the version from a raw Image, print it directly
	sed -i "s|^ui_print \"- Kernel: .*|ui_print \"- Kernel: $RELEASE_STRING\"\nui_print \"- Built: $BUILD_TIMESTAMP\"|" "$anykernel_dir/anykernel.sh"
	if [ "$variant" = SUSFS ]; then
		sed -i '/^flash_boot;/i ui_print "- Root  : KernelSU-Next + SUSFS (built-in)";' "$anykernel_dir/anykernel.sh"
	fi

	mkdir -p "$RELEASE_DIR"
	ZIP_FILE=$RELEASE_DIR/$name.zip
	rm -f "$ZIP_FILE"
	(cd "$anykernel_dir" && zip -qr9 "$ZIP_FILE" * -x README.md '*placeholder')
	cp "$image" "$RELEASE_DIR/$name-Image.gz"
}

# The OPLUS drivers are modules, and the zip only has the kernel image. Pack
# them on their own, zsmalloc is there because the zram driver needs it.
package_modules() {
	local object_dir=$1 staging=$1/modules-staging module

	MODULES_FILE=
	[ -f "$KERNEL_DIR/$DRIVERS_FRAGMENT" ] || return 0
	rm -rf "$staging"
	mkdir -p "$staging"
	while read -r module; do
		llvm-strip --strip-debug -o "$staging/$(basename "$module")" "$module"
	done < <(find "$object_dir/drivers/oplus" "$object_dir/mm/zsmalloc.ko" -name '*.ko')
	[ -f "$staging/oplus_bsp_hybridswap_zram.ko" ] || die "the OPLUS modules were not built"

	MODULES_FILE=${ZIP_FILE%.zip}-modules.tar.gz
	tar -C "$staging" --sort=name --owner=0 --group=0 -czf "$MODULES_FILE" .
}

# A KernelSU module which loads the scheduler drivers of this build at boot.
package_kernelsu() {
	local staging=$1/modules-staging module_dir=$1/kernelsu module

	KERNELSU_FILE=
	[ -f "$staging/oplus_bsp_sched_assist.ko" ] || return 0
	rm -rf "$module_dir"
	cp -r "$ROOT/kernelsu" "$module_dir"
	mkdir "$module_dir/modules"
	while read -r module; do
		cp "$staging/$module.ko" "$module_dir/modules/"
	done < "$module_dir/modules.load"
	cp "$KERNEL_DIR/COPYING" "$module_dir/LICENSE"
	echo "$RELEASE_STRING" > "$module_dir/kernel.release"
	sed -i -e "s|@VERSION@|$CODENAME-$(jakarta_date +%Y%m%d)|" \
		-e "s|@VERSION_CODE@|$(jakarta_date +%Y%m%d)|" \
		-e "s|@KERNEL@|$RELEASE_STRING|" "$module_dir/module.prop"

	KERNELSU_FILE=${ZIP_FILE%.zip}-KernelSU-module.zip
	rm -f "$KERNELSU_FILE"
	(cd "$module_dir" && zip -qr9 "$KERNELSU_FILE" *)
}
