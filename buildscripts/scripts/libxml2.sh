#!/bin/bash -e

. ../../include/path.sh

[ -f configure ] || ./autogen.sh --host=$ndk_triple --without-python

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	make clean
	exit 0
else
	exit 255
fi

$0 clean # separate building not supported, always clean

args=()
# Newer distributions no longer have libxml2.so.2.
[[ "$ndk_triple" == *"pc-linux-gnu"* ]] && args+=(--disable-shared --with-pic --without-zlib --without-lzma)

./configure \
	--host=$ndk_triple \
	--without-python \
	--without-iconv \
	"${args[@]}"
make -j$cores
make DESTDIR="$prefix_dir" install
