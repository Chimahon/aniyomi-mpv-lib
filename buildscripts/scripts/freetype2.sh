#!/bin/bash -e

. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $build
	exit 0
else
	exit 255
fi

unset CC CXX # meson wants these unset

# Android links the NDK's zlib; desktop has no sysroot zlib and the wrap
# download is disabled, so gzip-font support is dropped there.
ft_args=()
if [[ "$ndk_triple" != *"android"* ]]; then
	ft_args=(-Dzlib=disabled)
fi

meson setup $build --cross-file "$prefix_dir"/crossfile.txt "${ft_args[@]}"

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install
