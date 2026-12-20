#!/usr/bin/env bash
set -euo pipefail

PART="/dev/sda3"
MNT="/mnt/pixel6_ssd"
IMG="/home/neoshui/下载/pixel6/debian-arm64/debian-oriole.img"
MESA_LIB="/home/neoshui/下载/pixel6/mesa-build/out-arm64/opt/mesa-gs101/lib"
BCMDHD="/home/neoshui/下载/pixel6/gs101-mainline/bcmdhd/bcmdhd.ko"

if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo bash $0"
    exit 1
fi

LABEL="$(lsblk -no LABEL "$PART")"
if [ "$LABEL" != "PIXEL6_DEBIAN" ]; then
    echo "安全中止: $PART 卷标为 '$LABEL'，不是 'PIXEL6_DEBIAN'！"
    exit 1
fi

umount "$MNT" 2>/dev/null || true

echo "=== 1. 写入干净的 Debian 13 基础镜像到 $PART ==="
dd if="$IMG" of="$PART" bs=4M status=progress conv=fsync

echo "=== 2. 校验并扩容 $PART 至 60 GiB ==="
e2fsck -fy "$PART"
resize2fs "$PART"

echo "=== 3. 挂载并预装全部已验证修复（Wi-Fi / 蓝牙 / Mali-G78 / 优化）==="
mkdir -p "$MNT"
mount "$PART" "$MNT"

# 3.1 修复版 Wi-Fi 驱动 bcmdhd.ko
cp -f "$BCMDHD" "$MNT/lib/modules/7.2.0-rc3-g850061c79264-dirty/updates/bcmdhd.ko"

# 3.2 Mali-G78 (Panfrost) 补丁版 Mesa 25.0.7
mkdir -p "$MNT/opt/mesa-gs101"
cp -a "$MESA_LIB" "$MNT/opt/mesa-gs101/"

# 3.3 NetworkManager 忽略 bcmdhd 辅助接口，防止空指针
mkdir -p "$MNT/etc/NetworkManager/conf.d"
cat > "$MNT/etc/NetworkManager/conf.d/10-ignore-aware.conf" <<'CONF'
[device-ignore-bcmdhd-aux]
match-device=interface-name:aware_nmi*;interface-name:radiotap*;interface-name:p2p-dev-aware*
managed=0
CONF

# 3.4 禁用冲突与超时服务
rm -f "$MNT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service" \
      "$MNT/etc/systemd/system/multi-user.target.wants/gs101-decon-refresh.service" \
      "$MNT/etc/modprobe.d/blacklist-bcmdhd-boot.conf"
ln -sf /dev/null "$MNT/etc/systemd/system/boot.mount"

# 3.5 USB 禁自动休眠 + journald 纯内存 + locale
mkdir -p "$MNT/etc/udev/rules.d" "$MNT/etc/systemd/journald.conf.d"
echo 'ACTION=="add|change", SUBSYSTEM=="usb", ATTR{power/control}="on"' > "$MNT/etc/udev/rules.d/99-usb-no-autosuspend.rules"
cat > "$MNT/etc/systemd/journald.conf.d/volatile.conf" <<'CONF'
[Journal]
Storage=volatile
RuntimeMaxUse=64M
CONF
echo "LANG=C.UTF-8" > "$MNT/etc/default/locale"

# 3.6 蓝牙 MAC 自启 + CPU 10ms schedutil 调频
cat > "$MNT/etc/systemd/system/pixel6-bt-addr.service" <<'SVC'
[Unit]
Description=Configure Pixel 6 BCM4389 Bluetooth Public Address
After=bluetooth.target
Before=bluetooth.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for i in 1 2 3 4 5; do [ -d /sys/class/bluetooth/hci0 ] && break; sleep 1; done; /usr/bin/btmgmt -i hci0 public-addr 02:43:89:10:06:01 || true'

[Install]
WantedBy=multi-user.target
SVC
ln -sf /etc/systemd/system/pixel6-bt-addr.service "$MNT/etc/systemd/system/multi-user.target.wants/pixel6-bt-addr.service"

cat > "$MNT/etc/systemd/system/pixel6-cpufreq-tune.service" <<'SVC'
[Unit]
Description=Pixel 6 GS101 schedutil 10ms rate limit (reduce ACPM IPC stutter)
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo 10000 > /sys/devices/system/cpu/cpufreq/schedutil/rate_limit_us'

[Install]
WantedBy=multi-user.target
SVC
ln -sf /etc/systemd/system/pixel6-cpufreq-tune.service "$MNT/etc/systemd/system/multi-user.target.wants/pixel6-cpufreq-tune.service"

# 3.7 预置 Phosh 配置（装完 phosh 包即开即用 Mali-G78 硬解）
mkdir -p "$MNT/etc/phosh" "$MNT/etc/systemd/system/phosh.service.d" "$MNT/usr/local/bin"
cat > "$MNT/etc/phosh/phoc.ini" <<'INI'
[core]
xwayland = false

[output:DSI-1]
mode = 1080x2400@60Hz
scale = 2.5
INI

cat > "$MNT/usr/local/bin/phosh-session-gs101" <<'SCRIPT'
#!/bin/sh
export LANG=C.UTF-8
export XDG_CURRENT_DESKTOP=Phosh:GNOME
export XDG_SESSION_DESKTOP=phosh
export XDG_SESSION_TYPE=wayland
export LD_LIBRARY_PATH=/opt/mesa-gs101/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export GBM_BACKENDS_PATH=/opt/mesa-gs101/lib/gbm
export WLR_DRM_DEVICES=/dev/dri/card0:/dev/dri/card1
export WLR_RENDERER=gles2
exec /usr/bin/phoc -S -C /etc/phosh/phoc.ini -E "env -u LD_LIBRARY_PATH -u GBM_BACKENDS_PATH XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_DESKTOP=phosh XDG_SESSION_TYPE=wayland GSK_RENDERER=cairo GDK_BACKEND=wayland /usr/libexec/phosh"
SCRIPT
chmod +x "$MNT/usr/local/bin/phosh-session-gs101"

cat > "$MNT/etc/systemd/system/phosh.service.d/pixel6.conf" <<'CONF'
[Service]
CPUAffinity=6 7
ExecStart=
ExecStart=/usr/sbin/capsh --noamb -- -c "exec /usr/local/bin/phosh-session-gs101"
ExecStartPost=
ExecStartPost=+/bin/busybox chvt 7
CONF

# 3.8 保持干净的同步与卸载
sync
df -h "$MNT"
umount "$MNT"
rmdir "$MNT"

echo "=== 完成！/dev/sda3 (60G SSD) 已全部就绪 ==="
echo "下一步：把 SSD 插到扩展坞上（拔掉旧 U 盘），手机进 Fastboot 引导，"
echo "开机进 SSH 后只需一条命令安装 Phosh（SSD 上大约 1~2 分钟）："
echo "  echo 'pixel:123456' | chpasswd && apt-get update && apt-get install -y --no-install-recommends bluez usbutils mesa-utils phosh phosh-core phoc squeekboard kgx fonts-wqy-zenhei && systemctl enable --now phosh"
