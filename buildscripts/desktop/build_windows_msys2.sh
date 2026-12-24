#!/bin/bash
set -euo pipefail
# Native Windows (MSYS2 UCRT64) build of the desktop MPV + FFmpeg natives:
#   mpv.dll      - fork-patched mpv linked against shared FFmpeg DLLs
#   player.dll   - this repo's JNI glue (-DMPV_DESKTOP, thumbnail path still stubbed)
#   ffmpeg.exe / ffprobe.exe + shared av*/sw* DLLs (incl. libsvtav1)
# plus runtime DLLs, packed as mpv-desktop-windows-x86_64.zip.
#
# All dependency sources come from include/download-deps.sh (same pins and
# patches as the Android/Linux builds). Unlike the Android cross scripts this
# uses the MSYS2 native toolchain: no crossfiles, no sysroot symlinks, plain
# `--prefix="$PREFIX"` installs. Run from an MSYS2 UCRT64 shell
# (see .github/workflows/build_mpv_desktop.yml).

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SELF_DIR/../.." && pwd)"
BUILDSCRIPTS="$ROOT/buildscripts"
DEPS="$BUILDSCRIPTS/deps"
PREFIX="$BUILDSCRIPTS/prefix/windows"
cores="${cores:-$(nproc)}"

# Fresh dependency clones on Windows must keep LF so the pinned patches apply;
# normalize the checked-out patch files too.
git config --global core.autocrlf false
sed -i 's/\r$//' "$BUILDSCRIPTS"/patches/*.patch

cd "$BUILDSCRIPTS"
WGET=wget bash ./include/download-deps.sh

mkdir -p "$PREFIX/bin" "$PREFIX/include" "$PREFIX/lib/pkgconfig"
SVT_PC="$(find /ucrt64/lib/pkgconfig /ucrt64/share/pkgconfig -maxdepth 1 -iname 'svtav1enc.pc' 2>/dev/null | head -1 || true)"
if [ -n "$SVT_PC" ]; then
  UCRT64_WIN="$(cygpath -m /ucrt64)"
  sed -e "s|^prefix=.*|prefix=$UCRT64_WIN|" \
      -e "s|^includedir=.*|includedir=$UCRT64_WIN/include|" \
      -e "s|^libdir=.*|libdir=$UCRT64_WIN/lib|" \
      "$SVT_PC" > "$PREFIX/lib/pkgconfig/SvtAv1Enc.pc"
  # Windows pkgconf relocates ${prefix} to the directory containing the .pc file
  # (--define-prefix is on by default), so this .pc under "$PREFIX" resolves to
  # "$PREFIX/include" + "$PREFIX/lib" instead of /ucrt64. Mirror the MSYS2
  # headers/import libraries into our prefix so those relocated paths exist.
  if [ -d /ucrt64/include/svt-av1 ] && [ -f /ucrt64/lib/libSvtAv1Enc.dll.a ]; then
    rm -rf "$PREFIX/include/svt-av1"
    cp -r /ucrt64/include/svt-av1 "$PREFIX/include/"
    cp -f /ucrt64/lib/libSvtAv1Enc.dll.a "$PREFIX/lib/"
    cp -f /ucrt64/lib/libSvtAv1Enc.a "$PREFIX/lib/" 2>/dev/null || true
  else
    echo "ERROR: svt-av1 headers/import lib missing under /ucrt64"
    exit 1
  fi
else
  echo "ERROR: SvtAv1Enc.pc not found under /ucrt64 (install mingw-w64-ucrt-x86_64-svt-av1)"
  exit 1
fi

export PATH="$PREFIX/bin:$PATH"
# pkgconf is a native Windows binary: give it a Windows-style path.
export PKG_CONFIG_LIBDIR="$(cygpath -m "$PREFIX/lib/pkgconfig")"
unset PKG_CONFIG_PATH
export CC=gcc CXX=g++ AR=ar RANLIB=ranlib

echo "=== mbedtls ==="
cd "$DEPS/mbedtls"
make -j$cores CC="$CC" AR="$AR" RANLIB="$RANLIB" LDFLAGS="-lws2_32 -lbcrypt" no_test
# mbedtls' install target treats DESTDIR as the install prefix.
make DESTDIR="$PREFIX" LDFLAGS="-lws2_32 -lbcrypt" install

echo "=== libxml2 ==="
cd "$DEPS/libxml2"
# The pinned source archive is a git snapshot without ./configure.
if [ ! -f configure ]; then
  ./autogen.sh --without-python
fi
./configure --prefix="$PREFIX" --enable-static --disable-shared \
  --without-python --without-iconv --without-lzma --without-zlib
make -j$cores
make install

echo "=== dav1d ==="
cd "$DEPS/dav1d"
rm -rf _build
meson setup _build --prefix="$PREFIX" --default-library=static \
  -Denable_tests=false -Denable_tools=false
ninja -C _build -j$cores
ninja -C _build install

echo "=== ffmpeg ==="
cd "$DEPS/ffmpeg"
echo "--- SvtAv1Enc diagnostics ---"
ls /ucrt64/lib/pkgconfig | grep -i svt || echo "no svt .pc in /ucrt64/lib/pkgconfig"
ls /ucrt64/lib | grep -i svt || echo "no svt libs in /ucrt64/lib"
cat "$PREFIX/lib/pkgconfig/SvtAv1Enc.pc" || true
pkg-config --exists --print-errors "SvtAv1Enc >= 0.9.0" && echo "pkg-config OK" || echo "pkg-config FAILED"
pkg-config --cflags --libs SvtAv1Enc || true
if ! ./configure --prefix="$PREFIX" --target-os=mingw32 --arch=x86_64 \
  --enable-shared --disable-static --enable-gpl --enable-version3 \
  --disable-debug --disable-vulkan --disable-devices \
  --disable-stripping --disable-doc \
  --enable-ffmpeg --enable-ffprobe --disable-ffplay \
  --enable-schannel --enable-libdav1d --enable-libxml2 --enable-libsvtav1 \
  --pkg-config=pkg-config \
  --extra-cflags="-I$PREFIX/include" --extra-ldflags="-L$PREFIX/lib" \
  --extra-libs="-lws2_32 -lbcrypt -lsecur32 -lcrypt32 -lpthread"; then
  echo "=== ffmpeg configure failed: tail of ffbuild/config.log ==="
  tail -n 80 ffbuild/config.log || true
  exit 1
fi
make -j$cores
make install

echo "=== freetype2 ==="
cd "$DEPS/freetype2"
rm -rf _build
meson setup _build --prefix="$PREFIX" --default-library=static \
  -Dzlib=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled \
  -Dharfbuzz=disabled -Dtests=disabled
ninja -C _build -j$cores
ninja -C _build install

echo "=== fribidi ==="
cd "$DEPS/fribidi"
rm -rf _build
meson setup _build --prefix="$PREFIX" --default-library=static -Dtests=false -Ddocs=false
ninja -C _build -j$cores
ninja -C _build install

echo "=== harfbuzz ==="
cd "$DEPS/harfbuzz"
rm -rf _build
meson setup _build --prefix="$PREFIX" --default-library=static -Dtests=disabled -Ddocs=disabled
ninja -C _build -j$cores
ninja -C _build install

echo "=== unibreak ==="
cd "$DEPS/unibreak"
./configure --prefix="$PREFIX" --with-pic --enable-static --disable-shared
make -j$cores
make install

echo "=== fontconfig ==="
cd "$DEPS/fontconfig"
./configure --prefix="$PREFIX" --enable-static --disable-shared --with-pic \
  --enable-libxml2 --disable-docs --disable-nls --disable-cache-build
make -j$cores
make install

echo "=== libass ==="
cd "$DEPS/libass"
if [ ! -f configure ]; then
  ./autogen.sh
fi
./configure --prefix="$PREFIX" --enable-static --disable-shared --with-pic \
  --enable-libunibreak --enable-fontconfig
make -j$cores
make install

echo "=== lua ==="
cd "$DEPS/lua"
# The mingw target only builds lua52.dll; mpv statically links Lua 5.2 via
# pkg-config (lua.pc), so build the plain static library instead.
make -j$cores CC="$CC" AR="$AR rc" RANLIB="$RANLIB" generic
cp src/liblua.a "$PREFIX/lib/"
cp src/lua.h src/luaconf.h src/lualib.h src/lauxlib.h "$PREFIX/include/"
mkdir -p "$PREFIX/lib/pkgconfig"
cat > "$PREFIX/lib/pkgconfig/lua.pc" <<EOF
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: Lua
Description: Lua 5.2
Version: 5.2.4
Libs: -L\${libdir} -llua
Cflags: -I\${includedir}
EOF

echo "=== libplacebo ==="
cd "$DEPS/libplacebo"
rm -rf _build
meson setup _build --prefix="$PREFIX" --default-library=static \
  -Dvulkan=disabled -Ddemos=false
ninja -C _build -j$cores
ninja -C _build install
# mpv links libplacebo's static archive with the C linker; expose the C++
# runtime as a normal pkg-config link dependency instead of a private one.
sed -i '/^Libs:/ s|$| -lstdc++|' "$PREFIX/lib/pkgconfig/libplacebo.pc"

echo "=== mpv ==="
cd "$DEPS/mpv"
rm -rf _build
# Static fontconfig needs libxml2, which pkg-config lists as a private
# dependency; shared ffmpeg no longer pulls it onto the link line for us.
export LDFLAGS="${LDFLAGS:-} $(pkg-config --libs libxml-2.0)"
# d3d-hwaccel is disabled: there is no shaderc/spirv-cross here, so mpv's
# d3d11 vo is off and its vf_d3d11vpp would reference helpers that are only
# built for that vo. The GPU output still goes through libplacebo.
meson setup _build --prefix="$PREFIX" --default-library=shared \
  -Diconv=disabled -Dlua=enabled -Dlibmpv=true -Dcplayer=false \
  -Dmanpage-build=disabled -Dd3d-hwaccel=disabled
ninja -C _build -j$cores
ninja -C _build install

echo "=== libplayer glue + package ==="
JH="$(cygpath -u "$JAVA_HOME")"
test -f "$JH/include/jni.h"
DLL="$(ls "$PREFIX"/bin/libmpv-*.dll | head -1)"
echo "libmpv binary: $DLL"
mkdir -p "$ROOT/pkg"
cd "$ROOT"
PY="$(command -v python3 || command -v python)"
"$PY" buildscripts/desktop/gen_mpv_def.py "$DLL" mpv.def objdump
dlltool -d mpv.def -l libmpv-as-mpv.a
g++ -shared -O2 -std=c++20 \
  -DMPV_DESKTOP -DMPV_DESKTOP_THUMBNAIL_STUB \
  app/src/main/jni/*.cpp \
  -I"$PREFIX/include" -I"$JH/include" -I"$JH/include/win32" \
  libmpv-as-mpv.a -static-libgcc -static-libstdc++ \
  -o pkg/player.dll
cp "$DLL" pkg/mpv.dll
cp "$PREFIX"/bin/av*.dll "$PREFIX"/bin/sw*.dll pkg/
cp "$PREFIX/bin/ffmpeg.exe" "$PREFIX/bin/ffprobe.exe" pkg/
cp /ucrt64/bin/libwinpthread-1.dll pkg/
# Recursively bundle any non-system MSYS2 UCRT64 DLL imported by pkg/*.dll or pkg/*.exe
# (e.g. libSvtAv1Enc.dll, libbz2-1.dll, libiconv-2.dll, liblzma-5.dll, libz-1.dll, libstdc++-6.dll, libgcc_s_seh-1.dll).
changed=1
while [ "$changed" -eq 1 ]; do
  changed=0
  for bin in pkg/*.dll pkg/*.exe; do
    for dep in $(objdump -p "$bin" | awk '/DLL Name:/{print $3}'); do
      if [ ! -f "pkg/$dep" ] && [ -f "/ucrt64/bin/$dep" ]; then
        echo "bundling runtime DLL: $dep (needed by $(basename "$bin"))"
        cp "/ucrt64/bin/$dep" pkg/
        changed=1
      fi
    done
  done
done
strip --strip-unneeded pkg/mpv.dll pkg/player.dll pkg/av*.dll pkg/sw*.dll
strip pkg/ffmpeg.exe pkg/ffprobe.exe
cp LICENSE pkg/
echo "=== mpv.dll imports ==="
objdump -p pkg/mpv.dll | grep "DLL Name"
echo "=== player.dll imports ==="
objdump -p pkg/player.dll | grep "DLL Name"
echo "=== package sizes ==="
ls -lh pkg
rm -f mpv-desktop-windows-x86_64.zip
(cd pkg && zip -r ../mpv-desktop-windows-x86_64.zip .)
ls -lh mpv-desktop-windows-x86_64.zip
