#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo $0"
    exit 1
fi

OUT_DIR="/home/neoshui/下载/pixel6/debian-arm64"
IMG="$OUT_DIR/debian-oriole.img"
MNT="$OUT_DIR/mnt"
mkdir -p "$OUT_DIR" "$MNT"

echo "== 1. 创建 4 GiB ext4 镜像 (LABEL=PIXEL6_DEBIAN) =="
truncate -s 4G "$IMG"
mkfs.ext4 -F -L PIXEL6_DEBIAN "$IMG"

cleanup() {
    umount "$MNT/dev/pts" 2>/dev/null || true
    umount "$MNT/dev" 2>/dev/null || true
    umount "$MNT/proc" 2>/dev/null || true
    umount "$MNT/sys" 2>/dev/null || true
    umount "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

mount -o loop "$IMG" "$MNT"

echo "== 2. 使用 debootstrap 安装 Debian ARM64 (trixie) =="
debootstrap --arch=arm64 --include=openssh-server,sudo,iproute2,isc-dhcp-client,vim,python3,ca-certificates,busybox-static,systemd-sysv \
    trixie "$MNT" https://mirrors.tuna.tsinghua.edu.cn/debian/

echo "== 3. 配置主机名、root 密码、SSH 与 DECON0 屏幕刷新服务 =="
echo "pixel6-debian" > "$MNT/etc/hostname"
cat <<'EOF' > "$MNT/etc/hosts"
127.0.0.1 localhost pixel6-debian
EOF

chroot "$MNT" /bin/bash -c 'echo "root:pixel6" | chpasswd'
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' "$MNT/etc/ssh/sshd_config"

# 后台每秒触发 GS101 DECON0 屏幕刷新服务，保证屏幕实时显示 Debian 终端
cat <<'EOF' > "$MNT/etc/systemd/system/gs101-decon-refresh.service"
[Unit]
Description=GS101 DECON0 Command-Mode Panel Refresh
DefaultDependencies=no
After=local-fs.target

[Service]
Type=simple
ExecStart=/bin/sh -c 'while true; do /bin/busybox devmem 0x1c300030 32 0x3061 2>/dev/null; /bin/busybox devmem 0x1c300050 32 0x8010003f 2>/dev/null; sleep 0.2; done'
Restart=always

[Install]
WantedBy=multi-user.target
EOF
ln -sf /etc/systemd/system/gs101-decon-refresh.service "$MNT/etc/systemd/system/multi-user.target.wants/gs101-decon-refresh.service"

# 自动为拓展坞有线网卡启用 DHCP
mkdir -p "$MNT/etc/systemd/network"
cat <<'EOF' > "$MNT/etc/systemd/network/20-wired.network"
[Match]
Name=en* eth*

[Network]
DHCP=yes
EOF
ln -sf /lib/systemd/system/systemd-networkd.service "$MNT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"

cleanup
trap - EXIT
chown neoshui:neoshui "$IMG"
echo ""
echo "========================================================"
echo "完成！Debian ARM64 镜像已生成: $IMG"
echo "root 默认密码: pixel6"
echo "下一步请插入 U 盘，用 lsblk 确认 U 盘设备名（如 /dev/sdX）后写入："
echo "  sudo dd if=$IMG of=/dev/sdX bs=4M status=progress conv=fsync"
echo "========================================================"
