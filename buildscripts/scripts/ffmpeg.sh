#!/bin/bash -e

. ../../include/path.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$ndk_suffix
	exit 0
else
	exit 255
fi

mkdir -p _build$ndk_suffix
cd _build$ndk_suffix

# Desktop targets (win64 mingw cross / linux64 native): static ffmpeg so the
# shipped libmpv is one self-contained binary, like the Android .so.
if [[ "$ndk_triple" == *"mingw"* ]]; then
	target_os=mingw32
	cross_prefix=x86_64-w64-mingw32-
	nm_bin=x86_64-w64-mingw32-nm
elif [[ "$ndk_triple" == *"pc-linux-gnu"* ]]; then
	target_os=linux
	cross_prefix=
	nm_bin=nm
else
	target_os=android
	cross_prefix=$ndk_triple-
	nm_bin=llvm-nm
fi

cpu=armv7-a
[[ "$ndk_triple" == "aarch64"* ]] && cpu=armv8-a
[[ "$ndk_triple" == "x86_64"* ]] && cpu=generic
[[ "$ndk_triple" == "i686"* ]] && cpu="i686 --disable-asm"

cpuflags=
[[ "$ndk_triple" == "arm"* ]] && cpuflags="$cpuflags -mfpu=neon -mcpu=cortex-a8"

extra_ldflags="-L$prefix_dir/lib"
extra_libs=
if [[ "$ndk_triple" == *"mingw"* ]]; then
	# static mbedtls pulls Winsock/BCrypt symbols. These must come AFTER the
	# libraries on the link line (test_ld puts LDFLAGS before the objects),
	# so pass --extra-libs rather than --extra-ldflags.
	extra_libs="-lws2_32 -lbcrypt"
fi

args=(
	--target-os=$target_os
	--arch=${ndk_triple%%-*} --cpu=$cpu
	--extra-cflags="-I$prefix_dir/include $cpuflags" --extra-ldflags="$extra_ldflags" --extra-libs="$extra_libs"

	--disable-vulkan
	--disable-{stripping,doc}
	# to keep the build lean we disable some features quite aggressively:
	# - devices: no practical use on Android (or desktop v1)
	--disable-devices
)

if [ "$target_os" == "android" ]; then
	args+=(
		--disable-programs
		--enable-cross-compile
		--cross-prefix=$cross_prefix --cc=$CC --pkg-config=pkg-config --nm=$nm_bin
		--enable-{jni,mediacodec,mbedtls,libdav1d,libxml2} --disable-static --enable-shared --enable-{gpl,version3}
	)
elif [ "$target_os" == "linux" ]; then
	if [ -f /usr/lib/x86_64-linux-gnu/pkgconfig/SvtAv1Enc.pc ]; then
		mkdir -p "$prefix_dir/include" "$prefix_dir/lib/pkgconfig"
		ln -sfn /usr/include/svt-av1 "$prefix_dir/include/svt-av1"
		cp -a /usr/lib/x86_64-linux-gnu/libSvtAv1Enc.so* "$prefix_dir/lib/"
		sed -e 's|^prefix=.*|prefix=/|' -e 's|^includedir=.*|includedir=/include|' -e 's|^libdir=.*|libdir=/lib|' \
			/usr/lib/x86_64-linux-gnu/pkgconfig/SvtAv1Enc.pc > "$prefix_dir/lib/pkgconfig/SvtAv1Enc.pc"
	fi
	args+=(
		--enable-ffmpeg --enable-ffprobe --disable-ffplay
		--enable-{mbedtls,libdav1d,libxml2,libsvtav1} --disable-static --enable-shared --enable-{gpl,version3} --disable-debug
	)
	export PKG_CONFIG_PATH="$prefix_dir/lib/pkgconfig"
	export PKG_CONFIG_LIBDIR="$prefix_dir/lib/pkgconfig"
else
	if [ -n "$cross_prefix" ]; then
		args+=(--enable-cross-compile --cross-prefix=$cross_prefix --cc=$CC --pkg-config=pkg-config --nm=$nm_bin)
	fi
	args+=(--disable-programs --enable-{mbedtls,libdav1d,libxml2} --enable-static --disable-shared --enable-{gpl,version3} --disable-debug)
	# Desktop prefix lives outside the sysroot; point configure's pkg-config
	# at it explicitly (the Android crossfile does this via meson).
	export PKG_CONFIG_PATH="$prefix_dir/lib/pkgconfig"
	export PKG_CONFIG_LIBDIR="$prefix_dir/lib/pkgconfig"
fi

../configure "${args[@]}"

make -j$cores
make DESTDIR="$prefix_dir" install
