#bypass check for LD_LIBRARY_PATH **ONLY** if thinlinc session is active
TL=$(echo $LD_LIBRARY_PATH | grep thinlinc)
if [ ! -z $TL ]; then
	unset LD_LIBRARY_PATH
fi

#source the yocto environment
. /opt/oecore-x86_64/environment-setup-cortexa7t2hf-neon-oe-linux-gnueabi

# the perl in the SDK lacks modules needed by the 6.18 build: use the host one
export MAKEFLAGS="PERL=/usr/bin/perl"

message() {
        echo -e '\E[1;33m'$1'\E[0m'
}

# The .dtb files are copied with the names used by the 5.4 kernel, so that the
# FIT image and the bootloader do not need any change.
compile_dts() {
        for v in emmc-sd-card emmc-wifi emmc-wifi-iw61x nand-sd-card nand-wifi nand-wifi-iw61x; do
                make ARCH=arm nxp/imx/imx6ull-neutronic-$v.dtb || exit 1
                cp arch/arm/boot/dts/nxp/imx/imx6ull-neutronic-$v.dtb $2/imx6ull-var-dart-6ulcustomboard-$v.dtb
        done
}

if [ "$1" = "netboot" ]; then
	message "Compiling [netboot] version"
	CFG=imx_v7_neutronic_netboot_defconfig
elif [ ! -z "$1" ]; then
	echo opzione non riconosciuta [$1]
	exit
else
	CFG=imx_v7_neutronic_defconfig
fi

echo $CFG > .target
make $CFG

BUILDVER=$(cat .config | grep LOCALVERSION | awk -F'"' '{print substr($2,2)}')
OUTPUTDIR=build/$BUILDVER
rm -rf $OUTPUTDIR
mkdir -p $OUTPUTDIR

mkdir -p build/modules/
rm -rf arch/arm/boot/zImage

make -j4 zImage
if [ ! -f arch/arm/boot/zImage ]; then
        message "zImage missing!"
        exit
fi

compile_dts some-cfg $OUTPUTDIR

cp arch/arm/boot/zImage $OUTPUTDIR

if [ "$1" = "netboot" ]; then
	pushd $OUTPUTDIR
	ln -s imx6ull-var-dart-6ulcustomboard-emmc-wifi.dtb imx6ull-var-dart-5g-emmc_wifi.dtb
	ln -s imx6ull-var-dart-6ulcustomboard-nand-wifi.dtb imx6ull-var-dart-5g-nand_wifi.dtb
	popd
else
	# build modules
	rm -rf ./build/modules
	make ARCH=arm -j4 modules INSTALL_MOD_PATH=$PWD/build/modules
	make ARCH=arm -j4 modules_install INSTALL_MOD_PATH=$PWD/build/modules

	# WiFi driver for the NXP IW611/IW612 modules (DART-6UL-5G v2.2 or higher).
	# It is not part of the kernel tree:
	# git clone -b lf-6.18.20_2.0.0 https://github.com/nxp-imx/mwifiex.git ../mwifiex
	MWIFIEX_DIR=${MWIFIEX_DIR:-$PWD/../mwifiex}
	if [ -d "$MWIFIEX_DIR" ]; then
		MWIFIEX_OPT="CONFIG_SD8978=n CONFIG_SD8987=n CONFIG_SD9098=n CONFIG_PCIE9098=n CONFIG_SDIW610=n CONFIG_USBIW610=n CONFIG_SDAW693=n CONFIG_PCIEAW693=n CONFIG_SD9177=y"
		make ARCH=arm -j4 M="$MWIFIEX_DIR" KERNELDIR=$PWD $MWIFIEX_OPT modules || exit 1
		make ARCH=arm M="$MWIFIEX_DIR" KERNELDIR=$PWD $MWIFIEX_OPT INSTALL_MOD_PATH=$PWD/build/modules modules_install || exit 1
	else
		message "mwifiex not found in $MWIFIEX_DIR: no WiFi on IW611/IW612 boards"
	fi

	tar -C ./build/modules -czf $OUTPUTDIR/modules_$BUILDVER.tgz .
	
	#create itb
	./generate-itb.sh $PWD/$OUTPUTDIR $BUILDVER
fi

message "Output folder: $OUTPUTDIR"
ls -la $OUTPUTDIR
