# Pixel 6 (oriole / Tensor GS101) — Mainline Linux 7.2 USB 3.0 OTG + Debian 13 Phosh

在不修改、不清空任何 Android 原厂分区（`userdata` / `super` 等）的前提下，通过 `fastboot boot` 临时引导主线 Linux 7.2 内核（`7.2.0-rc3-g850061c79264-dirty`），从外置 USB 3.0 SSD（经带供电两级 USB-C 扩展坞）满速启动 **Debian 13 (Trixie) ARM64 + Phosh 0.46**，并启用 **Mali-G78 (Panfrost) OpenGL ES 3.1** 硬件加速。

## 实测结果摘要

| 项目 | 状态 | 实测数据 / 说明 |
|------|------|----------------|
| USB 3.0 SuperSpeed | ✅ 已打通 | `Bus 002` 全部 5000M；`PMA_LANE_MUX=0x3C`、`P2_U3=0x1203` |
| 外置 SSD 读写性能 | ✅ 已验证 | 256 MiB 直读 `~299 MB/s`（8.5× vs USB 2.0 `~35 MB/s`）；64 MiB 直写+sync `~201 MB/s`；SHA-256 校验 `PASS` |
| GPU 硬件加速 | ✅ 已启用 | 补丁版 Mesa 25.0.7（`Mali-G78` `0x9202`, `no_crc`），OpenGL ES 3.1 / Panfrost，`phoc` CPU 从 `72.3%` 降至 `~5%` |
| 充电 / PD 快充 | ✅ 已打通 | 换双 C 线后自动握手 **`9V / 2.16A` (~19.4W)** PD 3.0；`CHG_FV_DEFAULT_MV = 4300 mV` 作为天然 ~84% 电池保护上限（旁路维持，低于阈值自动快充回补） |
| 桌面环境 | ✅ 正常 | Phosh 0.46（Wayland，`gnome-session-manager` 完整拉起，`gsd-power` 原生亮度滑块与顶栏关机/重启可用） |
| 远程桌面 | ✅ 正常 | **`xrdp` + `XFCE4`（端口 `3389`）** 独立横屏电脑桌面（自适应分辨率）；另有 `wayvnc-nopower`（端口 `5900`）竖屏镜像 |
| 有线网卡 | ✅ 正常 | ASIX AX88179B（1000 Mbps 全双工） |
| 机内 Wi-Fi | ✅ 正常 | `bcmdhd.ko`（已修 NULL 解引用，强制 `power_save off`，5GHz 稳定连接） |
| 机内蓝牙 | ✅ 正常 | BCM4389C1（`hci0` 已上电） |
| 亮度 / 关机 / 重启 | ✅ 正常 | `udev` 授权 `video` 组 + `brightness` 工具；`polkit` 免密关机/重启 |
| systemd 状态 | ✅ 正常 | 0 个失败单元 |
| 机身扬声器 / 麦克风 | ❌ 未适配 | 依赖 Google AoC 协处理器（可用蓝牙耳机 / USB 声卡） |
| USB-C DP Alt Mode → HDMI | ❌ 硬件不支持 | Pixel 6/6 Pro/6a 物理未接线；建议用 `wayvnc` 或 DisplayLink |
| 相机 / 基带 / 部分传感器 | ❌ 未适配 | — |

## 目录结构

```text
.
├── patches/
│   ├── gs101-usb-otg-usb3-fix.patch   # USB-OTG Host + USB 3.0 5Gbps 修复（7 个内核文件）
│   ├── bcmdhd-wifi-null-deref.patch   # bcmdhd wl_cfg80211 NULL 解引用修复
│   └── mesa-25.0.7-gs101-g78.patch    # Mesa 25.0.7 新增 Mali-G78 (0x9202, no_crc)
├── dts/
│   └── gs101-oriole-usb3-host.dts.diff # usb2-phy + usb3-phy, super-speed, xhci-dma
├── initramfs/
│   └── init                           # Debian 13 USB-OTG 引导脚本（含 autosuspend=-1）
├── scripts/
│   ├── build-debian-usb.sh            # 构建 Debian 13 ARM64 基础 rootfs 镜像
│   ├── provision-ssd-sda3.sh          # 将系统部署到外置 SSD ext4 分区
│   └── mesa-build/
│       ├── cross-arm64.txt            # Meson arm64 交叉编译配置
│       └── run-build.sh               # Docker (debian:trixie) 交叉编译脚本
└── configs/
    ├── etc/
    │   ├── NetworkManager/conf.d/     # 忽略 aware_nmi* + 关闭 Wi-Fi 省电
    │   ├── phosh/phoc.ini             # DSI-1 1080x2400@60Hz
    │   ├── polkit-1/rules.d/          # 免密关机/重启
    │   ├── systemd/
    │   │   ├── system/                # 蓝牙地址、schedutil 调频、Wi-Fi 禁省电
    │   │   └── user/                  # mobi.phosh.Shell & gnome-session-manager drop-in
    │   └── udev/rules.d/              # 背光权限、禁用 USB 自动挂起
    ├── home/pixel/
    │   ├── .xsession                  # xrdp 独立 XFCE4 会话（隔离 D-Bus）
    │   └── .config/
    │       ├── wayvnc/config          # wayvnc 5900 配置
    │       └── systemd/user/wayvnc.service # wayvnc-nopower 用户服务
    └── usr/local/bin/
        ├── phosh-session-gs101        # 仅对 phoc 注入 /opt/mesa-gs101/lib 并启动 gnome-session
        └── brightness                 # 命令行亮度调节脚本
```

## 关键修复说明

### 1. USB-OTG Host 与 USB 3.0 5Gbps（`patches/gs101-usb-otg-usb3-fix.patch`）
1. **TCPCI / MAX77759 角色与模拟开关**（`tcpci.h`、`tcpci.c`、`tcpci_maxim.h`、`tcpci_maxim_core.c`）：新增 `set_roles` 回调，附着时关闭 BC1.2（`0x8f CHGDETEN=0`）并导通 D+/D- 模拟开关（`0x93 USBSW_CTRL=0x09`）；保护 Host 模式不被 PD Hub 转发的 `USB_COMM=0` 断开。
2. **Exynos5 USBDRD PHY**（`phy-exynos5-usbdrd.c`）：补齐 `power_on`/`power_off`/`set_mode`、UTMI/Q-Channel/OVCR 配置；清除 `CLKRST_LINK_PCLK_SEL`（`0x11100020 bit 7`）修复 `pipe_pclk = 0 Hz`；**新增 `pipe3_ready` 并在 `exynos5_usbdrd_orien_sw_set()` 中动态调用 `exynos5_usbdrd_usbdp_g2_v4_pma_lane_mux_sel()`**，解决开机无设备时 `PMA_LANE_MUX (0x110e02e0)` 被锁死在 `0x33`（reverse）导致无法枚举 USB 3.0 的问题。
3. **DWC3 Core**（`drivers/usb/dwc3/core.c`）：在 `__dwc3_set_mode(HOST)` 中提前调用 `phy_set_mode`，并在软复位后重配 `GSBUSCFG0`、`GUCTL`、`GFLADJ`、`GCTL_DSBLCLKGTNG`。
4. **MAX77759 Charger**（`max77759_charger.c`）：防止 `psy_work_item()` 关闭正在工作的 5V OTG Boost。
5. **DTS**（`dts/gs101-oriole-usb3-host.dts.diff`）：启用 `phys = <0xa1 0x00 0xa1 0x01>`（`usb2-phy` + `usb3-phy`）与 `maximum-speed = "super-speed"`。

### 2. Wi-Fi `bcmdhd`（`patches/bcmdhd-wifi-null-deref.patch`）
修复 `wl_cfg80211_disconnect()` 中 `wl_read_prof(WL_PROF_ACT)` 空指针解引用及多处 `wl_op_*` 对 `wdev->netdev` 的判空缺失；配合 `10-ignore-aware.conf` 与 `pixel6-wifi-nopowersave.service`（强制 `iw dev wlan0 set power_save off`）。

### 3. Mali-G78 GPU 加速（`patches/mesa-25.0.7-gs101-g78.patch`）
Debian 13 自带 Mesa 25.0.7 未收录 Tensor GS101 的 Mali-G78 ID（`0x9202`）。打补丁并添加 `.no_crc = true` 后在 Docker `debian:trixie` 中交叉编译安装至 `/opt/mesa-gs101/lib/`（与系统 `dpkg` 隔离），由 `/usr/local/bin/phosh-session-gs101` 仅对 `phoc` 注入环境变量。

### 4. PD 快充实测与 84% 电池保护阈值
使用双 C 线接支持 PD 3.0 的带供电扩展坞后，`tcpm` 自动从 Source PDO（`5V/1.5A`, `9V/2.16A`, `12V/2.37A`, `15V/2.6A`, `20V/2.87A`）中选中 **`9V / 2.16A` (~19.4W)**，`max77759-charger` 自动设置 `CHGIN_ILIM = 2.15A`（`CHGCC = 3.0A`）。
- 保留 `max77759_charger.c` 默认 `CHG_FV_DEFAULT_MV = 4300 mV`：在电量达 ~84%（`~4.25V–4.30V`）时自动进入 `DONE` 停充，由 `9V/2.16A` 直接维持整机供电；低于阈值自动回充，适合长期插电使用保护电池。
- 注意：`DONE` 期间 `CHG_OK=0`，`max77759-charger` 会显示 `status=Full` / `online=0`，实际供电状态以 `tcpm-source-psy-5-0025` 为准。

### 5. `gnome-session-manager` 与远程桌面
- **`gnome-session-manager`**：通过 user systemd drop-in 隔离 `LD_LIBRARY_PATH` / `GBM_BACKENDS_PATH` 并指定 `GSK_RENDERER=cairo`，仅让 `phoc` 加载 `/opt/mesa-gs101/lib`；`phosh-session-gs101` 恢复调用 `gnome-session --disable-acceleration-check --session=phosh`，2 秒内进入 running，恢复顶栏关机/重启及 `gsd-power` 原生亮度滑块。
- **独立横屏远程桌面（推荐）**：安装 `xrdp` + `xorgxrdp` + `xfce4`，配合 `configs/home/pixel/.xsession`（`dbus-run-session -- startxfce4`），Remmina 走 **RDP `10.0.0.62:3389`**（`pixel` / `123456`）即可获得标准横屏电脑桌面，与手机端竖屏 Phosh 互不影响。
- **竖屏镜像（可选）**：`wayvnc 0.9.1` 在 `phoc 0.46` 上因 `zwlr_output_power_manager_v1` 返回 `Output DSI-1 power state failure` 会一直发送 `#606060` 灰帧；将副本 `/usr/local/bin/wayvnc-nopower` 中协议名替换 1 字节跳过该接口后可正常抓取 `DSI-1` 画面（端口 `5900`）。

## 构建与启动要点

### 应用补丁
```bash
# 内核源码树（gs101-mainline）
git apply patches/gs101-usb-otg-usb3-fix.patch
git apply patches/bcmdhd-wifi-null-deref.patch

# 内核编译注意：启用 CONFIG_CMA_SIZE_MBYTES=128（避免 1080x2400 DRM dumb buffer ENOMEM）
# 交叉编译 Mesa 25.0.7（需要 Docker）
bash scripts/mesa-build/run-build.sh
```

### 标准启动顺序（重要）
```bash
# 手机进入 Fastboot（电源键 + 音量下）后执行：
fastboot boot oriole-uboot-gs101-usb3-test.img
```
推送完成后，**先保持电脑 USB 线连着 3~5 秒**，等屏幕跳过 `Starting kernel` 并出现白字：
```text
=== PIXEL 6 DEBIAN 13 ARM64 (USB-OTG BOOT, autosuspend=-1) ===
```
看到白字后再拔掉电脑线，插入带供电扩展坞（含已准备好的 `PIXEL6_DEBIAN` SSD 与键鼠）。

### 默认调试凭据
- SSH：`root` / `pixel6`
- Phosh 锁屏：`pixel` / `123456`
- 安全重启：`sync && reboot bootloader`

> 首次部署后请及时修改默认密码。

## 已知待测边界
- USB 3.0 内核下 USB-C **反插（`orientation=reverse`）** 尚未实测。
- `super-speed-plus`（10 Gbps Gen 2）受当前 5 Gbps 扩展坞/硬盘盒硬件上限限制未测。
- `max77759-charger` PD 快充尚未拉起。
