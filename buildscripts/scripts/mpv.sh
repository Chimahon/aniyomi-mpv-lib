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

# Static Fontconfig needs libxml2, which pkg-config lists as a private dependency.
export LDFLAGS="$LDFLAGS $(pkg-config --libs libxml-2.0)"

args=()
if [[ "$ndk_triple" == *"pc-linux-gnu"* ]]; then
	# Video and audio outputs link against the system's libraries. Fail if one is
	# missing: mpv would otherwise be built without it.
	export PKG_CONFIG_LIBDIR="$PKG_CONFIG_LIBDIR:/usr/lib/x86_64-linux-gnu/pkgconfig:/usr/share/pkgconfig"
	args+=(-D{x11,egl-x11,alsa,pulse}=enabled -D{wayland,jpeg}=disabled)
fi

meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	--default-library shared \
	-Diconv=disabled -Dlua=enabled \
	-Dlibmpv=true -Dcplayer=false \
	-Dmanpage-build=disabled \
	"${args[@]}"

ninja -C $build -j$cores
if [ -f $build/libmpv.a ]; then
	echo >&2 "Meson fucked up, forcing rebuild."
	$0 clean
	exec $0 build
fi
DESTDIR="$prefix_dir" ninja -C $build install
