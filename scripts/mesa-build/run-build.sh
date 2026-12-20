#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive
sed -i 's|http://deb.debian.org|http://mirrors.tuna.tsinghua.edu.cn|g' /etc/apt/sources.list.d/debian.sources 2>/dev/null || true
dpkg --add-architecture arm64
apt-get update -qq
apt-get install -y --no-install-recommends \
  meson ninja-build python3 python3-mako python3-yaml python3-packaging \
  bison flex pkgconf crossbuild-essential-arm64 binutils \
  libdrm-dev:arm64 libexpat1-dev:arm64 zlib1g-dev:arm64 libzstd-dev:arm64 \
  libelf-dev:arm64 libwayland-dev:arm64 wayland-protocols libwayland-egl-backend-dev:arm64 \
  libglvnd-dev:arm64 libdisplay-info-dev:arm64 libudev-dev:arm64

cd /work/mesa-25.0.7
rm -rf /work/build-arm64 /work/out-arm64
meson setup /work/build-arm64 \
  --cross-file /work/cross-arm64.txt \
  --prefix=/opt/mesa-gs101 \
  --buildtype=release \
  -Dplatforms=wayland \
  -Dgallium-drivers=panfrost,softpipe \
  -Dvulkan-drivers= \
  -Dglx=disabled \
  -Degl=enabled \
  -Dgbm=enabled \
  -Dgles1=disabled \
  -Dgles2=enabled \
  -Dopengl=true \
  -Dllvm=disabled \
  -Dglvnd=enabled \
  -Dvideo-codecs= \
  -Dbuild-tests=false \
  -Dtools=

ninja -C /work/build-arm64 -j$(nproc)
DESTDIR=/work/out-arm64 ninja -C /work/build-arm64 install
ls -lh /work/out-arm64/opt/mesa-gs101/lib/aarch64-linux-gnu/ /work/out-arm64/opt/mesa-gs101/lib/aarch64-linux-gnu/dri/
