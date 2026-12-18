#!/bin/bash -e

. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf "$build"
	exit 0
else
	exit 255
fi

mkdir -p "$build"
cd "$build"

fonts_args=()
if [[ "$ndk_triple" == *"android"* ]]; then
	fonts_args=(--with-default-fonts=/system/fonts,/product/fonts --with-add-fonts=no)
fi

../configure \
	--host="$ndk_triple" \
	--enable-static --disable-shared --with-pic \
	--enable-libxml2 --disable-docs --disable-nls --disable-cache-build \
	"${fonts_args[@]}"

make -j$cores
make DESTDIR="$prefix_dir" install
# Use pkg-config for dependencies instead of libtool's unstaged /usr/local paths.
rm -f "$prefix_dir/lib/libfontconfig.la"
