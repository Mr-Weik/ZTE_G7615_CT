# ZTE_G7615_CT

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 云编译中兴 ZXHN G7615（电信版 / ZX279132）ImmortalWrt 固件，支持 NPU 硬件转发、10G PON 及 MT7916 Wi-Fi 6。

本仓库**不含 OpenWrt 源码**，只放 GitHub Actions 配置和本机的 G7615 修复补丁。每次构建从上游 `fxfall/ZWRT` 的 `master` 拉取最新代码，打上 `patches/g7615-pcie-pll-ready-quirk.patch` 后，只编 G7615 一个机型。

> **不再锁定旧节点**：之前锁定 `3c655204b6`（Linux 7.3.9），是因为误以为 `a5050e60f9` 起的 NPU 大改导致 G7615 挂死。实机二分确认真正原因是 `75ec9d63e1` 在 `242-pci-zx279133-pcie.patch` 里把 `PHY+0x1dc` 的 `PLL_READY` 超时从 warning 改成致命 `return -ETIMEDOUT`，而本机 G7615 V1（VID=141）的该位始终为 0，尽管 U-Boot 已完成 SerDes 初始化、两路 PCIe Gen2 x1 和双 MT7916 HIF 全部正常。本地补丁恢复为「超时仅告警、不中止 probe」，已在最新 `master`（`8c7d5d7d8e` / 7.3.10）实机验证可进系统且 Wi-Fi 正常。上游现在只剩 `master` 一个分支，直接跟随即可。想临时试别的版本，手动触发时填 `upstream_ref`；要长期固定则改 workflow 的 `UPSTREAM_REF` 一行。

## 固件内置能力

每次构建都会固定编入（不再提供开关）：

- **Wi-Fi**：`kmod-mt7915e`、`kmod-mt7916-firmware`、`wpad-openssl`、`zte-wlan-caldata`、`kmod-zte-nnp-wed`、`zte-nnp-wed-diag`
- **ZMesh**：`luci-app-zmesh` + `zmeshd`、`zmeshd-ir`、`zmesh-ctl`、`zmesh-backhaul`、`zmesh-agent`（LuCI 入口：**网络 → ZMesh**）
- **honk 编译前提**：
  - 内核：`DEBUG_INFO_BTF`、`BPF_EVENTS`、`KPROBES`、`FTRACE`、`PERF_EVENTS`、`BPF_STREAM_PARSER`、`NETKIT`、`XDP_SOCKETS`（并显式关闭 `DEBUG_INFO_REDUCED`，否则 BTF 会被丢掉）
  - 软件包：`kmod-veth` `kmod-sched-core` `kmod-sched-bpf` `kmod-nft-core` `kmod-nft-queue` `kmod-nfnetlink-queue` `kmod-nf-conntrack` `kmod-tun` `kmod-nft-tproxy` `kmod-nft-socket` `kmod-nft-compat` `kmod-xdp-sockets-diag` `kmod-inet-diag` `kmod-netlink-diag` `kmod-ipt-core` `kmod-ipt-nat` `kmod-ipt-extra` `kmod-ipt-tproxy` `kmod-ipt-ipset` `libstdcpp6` `libgcc1`（Kconfig 符号为 `CONFIG_PACKAGE_libstdcpp=y` / `CONFIG_PACKAGE_libgcc=y`，实际安装包名带 ABI 后缀）
- **USB / ADB 基础**：`adb` `python3` `python3-requests` `usbutils` + `kmod-usb-hid` `kmod-usb-net-rndis` `kmod-usb-net-cdc-ether` `kmod-usb-serial-option` `kmod-usb-storage-uas`

> 只编**基础能力**，**不内置具体服务脚本**：honk（daeuniverse 源/安装脚本）和 USB 短信转发（`sms_.py` 等）需要刷机后自行安装，或另行通过 `files/` overlay 内置。

## 预留：修改默认 LAN IP

workflow 顶部的 `env` 里预留了 `LAN_IP`，**目前保持 `192.168.1.1` 不动**：

```yaml
env:
  LAN_IP: 192.168.1.1
```

以后要换网段，只改这一行即可。构建时会替换 `package/base-files/files/bin/config_generate` 里的 `lan) ipad=${ipaddr:-"192.168.1.1"}`，出厂/恢复出厂后 `network.lan.ipaddr`（以及 LuCI / SSH / DHCP 默认网关）即为新地址。注意：**保留配置升级不会改已有配置**，只对新刷或恢复出厂生效。

## 云编译

工作流：[`.github/workflows/build-g7615.yml`](.github/workflows/build-g7615.yml)

**触发方式**

- **定时自动构建**：每 8 小时构建一次（`cron: '37 */8 * * *'`，UTC 00:37 / 08:37 / 16:37，对应北京时间 08:37 / 16:37 / 次日 00:37）。每次都按上游 `master` 最新代码完整编译并打本地补丁，自动发布 GitHub Release；代码未变时也会照常重编一遍。
- 手动：`Actions` → `Build ZTE G7615 Firmware` → `Run workflow`（无条件编译）
- 推送本工作流文件或 `patches/` 下补丁时自动触发一次（用于验证配置改动），这次构建同样会发 Release
- 每次构建成功后会把本次上游 SHA 写回 `.github/upstream-sha` 并由 bot 提交，仅作记录；用的是 `GITHUB_TOKEN`，不会递归触发工作流。

> **为什么是定时而不实时**：上游 `fxfall/ZWRT` 不在我们控制下，没法给它挂 webhook / `repository_dispatch`，所以只能定时编译；实际开始时间取决于 GitHub schedule 排队延迟（通常几分钟到几十分钟）。
>
> 另一个 GitHub 的限制：仓库连续 60 天无任何活动时，schedule 会被自动停用，偶尔手动触发一次即可保活。

**手动触发的选项**

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `upstream_ref` | 空（= 跟随上游 `master` 最新） | 临时覆盖上游分支 / tag / commit，用来试新版本或躲开刚推的坏提交 |
| `upload_release` | 开启 | 手动触发时按勾选决定是否建 Release；定时 / 推送 workflow 触发的构建一律自动建 |

> 旧的 `with_wifi` 勾选已取消：Wi-Fi 现在无条件编入（早期没有 Wi-Fi 的版本已废弃）。

**编译配置（固定不变，与本地 `~/sync-zwrt-g7615.sh` 一致）**

```
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279132=y
CONFIG_TARGET_zte_zx279132_DEVICE_zte_g7615=y
CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y

# NPU / PON / Wi-Fi
CONFIG_PACKAGE_kmod-nnp=y
CONFIG_PACKAGE_zte-core=y
CONFIG_PACKAGE_zte-pon-tools=y
CONFIG_PACKAGE_kmod-zte-nnp-wed=y
CONFIG_PACKAGE_zte-nnp-wed-diag=y
CONFIG_PACKAGE_kmod-mt7915e=y
CONFIG_PACKAGE_kmod-mt7916-firmware=y
CONFIG_PACKAGE_wpad-openssl=y
CONFIG_PACKAGE_zte-wlan-caldata=y

# ZMesh
CONFIG_PACKAGE_luci-app-zmesh=y
CONFIG_PACKAGE_zmeshd=y
CONFIG_PACKAGE_zmeshd-ir=y
CONFIG_PACKAGE_zmesh-ctl=y
CONFIG_PACKAGE_zmesh-backhaul=y
CONFIG_PACKAGE_zmesh-agent=y

# honk 编译前提
CONFIG_PACKAGE_kmod-veth=y
CONFIG_PACKAGE_kmod-sched-core=y
CONFIG_PACKAGE_kmod-sched-bpf=y
CONFIG_PACKAGE_kmod-nft-core=y
CONFIG_PACKAGE_kmod-nft-queue=y
CONFIG_PACKAGE_kmod-nfnetlink-queue=y
CONFIG_PACKAGE_kmod-nf-conntrack=y
CONFIG_PACKAGE_kmod-tun=y
CONFIG_PACKAGE_kmod-nft-tproxy=y
CONFIG_PACKAGE_kmod-nft-socket=y
CONFIG_PACKAGE_kmod-nft-compat=y
CONFIG_PACKAGE_kmod-xdp-sockets-diag=y
CONFIG_PACKAGE_kmod-inet-diag=y
CONFIG_PACKAGE_kmod-netlink-diag=y
CONFIG_PACKAGE_kmod-ipt-core=y
CONFIG_PACKAGE_kmod-ipt-nat=y
CONFIG_PACKAGE_kmod-ipt-extra=y
CONFIG_PACKAGE_kmod-ipt-tproxy=y
CONFIG_PACKAGE_kmod-ipt-ipset=y
CONFIG_PACKAGE_libstdcpp=y
CONFIG_PACKAGE_libgcc=y
# ↑ Kconfig 选中后，固件/ manifest 中的实际安装包名为 libstdcpp6 / libgcc1

# USB / ADB 基础
CONFIG_PACKAGE_adb=y
CONFIG_PACKAGE_python3=y
CONFIG_PACKAGE_python3-requests=y
CONFIG_PACKAGE_usbutils=y
CONFIG_PACKAGE_kmod-usb-hid=y
CONFIG_PACKAGE_kmod-usb-net-rndis=y
CONFIG_PACKAGE_kmod-usb-net-cdc-ether=y
CONFIG_PACKAGE_kmod-usb-serial-option=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y

# honk 的内核前提：BTF / BPF / NETKIT
CONFIG_KERNEL_DEBUG_INFO=y
# CONFIG_KERNEL_DEBUG_INFO_REDUCED is not set
CONFIG_KERNEL_DEBUG_INFO_BTF=y
CONFIG_KERNEL_BPF_EVENTS=y
CONFIG_KERNEL_KPROBES=y
CONFIG_KERNEL_FTRACE=y
CONFIG_KERNEL_PERF_EVENTS=y
CONFIG_KERNEL_BPF_STREAM_PARSER=y
CONFIG_KERNEL_NETKIT=y
CONFIG_KERNEL_XDP_SOCKETS=y
```

`make defconfig` 之后会逐项硬校验上述所有配置（含内核 BTF/BPF 行），任何一项缺失或出现 `CONFIG_TARGET_MULTI_PROFILE=y` 都会直接报错中止，避免编出缺 Wi-Fi / 缺 honk 前提的固件。

编译完成后还会自动核对：
- `*.manifest` 必须包含 Wi-Fi、ZMesh、honk 依赖与 USB 关键包
- `vmlinux` 必须含 `.BTF` 段（否则 honk 跑不起来）

**产物**

`bin/targets/zte/zx279132/` 下两个文件：

| 文件 | 用途 |
| --- | --- |
| `*-squashfs-sysupgrade.bin` | 刷机包（tar + fwtool metadata），可落到闪存 |
| `*-initramfs-kernel.itb` | 内存引导镜像，RAM 启动、重启即丢，用于先试跑或救砖 |

> 上游 README 与 `docs/README.md` 仍写着 G7615「暂仅产出 `initramfs.itb`」，但代码在 **#139（2026-12-09）** 已经恢复了 `sysupgrade.bin` 生成，只是文档没同步。工作流两种产物都收，并校验 sysupgrade 包里含 `CONTROL` / `kernel` / `root`、rootfs 为 squashfs，以及 FIT 里的 `conf@132SG` 节点。

产物会同时出现在：Actions 运行页的 Artifacts（保留 30 天）、以及构建成功后的 Releases。

**耗时与资源**

完整 ImmortalWrt + Linux 7.3 内核（含 BTF）+ NPU 驱动，GitHub 4 核 runner 上通常 2～4 小时（开启 BTF 后内核编译更慢一些），工作流超时上限设 350 分钟。定时构建每 8 小时一次，一天 3 次；失败时会额外上传 `build.log` 方便定位。想改间隔只需要改 workflow 里 `schedule` 的 cron 一行。

## 本地补丁（仅针对本机 G7615 V1）

`patches/g7615-pcie-pll-ready-quirk.patch` 改动 `target/linux/zte/patches-7.3/242-pci-zx279133-pcie.patch`，包含两处修复：

1. **PLL_READY 误判**：`zx279132_pcie_serdes_init_locked()` 的 PLL 超时处理
   - 上游 `75ec9d63e1` 起，三次 `PHY+0x1dc BIT(6)` 轮询失败会 `return -ETIMEDOUT` 中止 PCIe probe，导致 NPU 初始化卡死并触发 60s 看门狗复位。
   - 本机 G7615 V1（VID=141）的 `PLL_READY` 位始终为 0（`phy1dc≈0x000e003c`），但 PCIe Gen2 x1 双链路和 MT7916 双 HIF 实际都能正常建链。
   - 补丁恢复 `75ec9d63e1` 之前的行为：超时后设置 `zx279133_phy_cold_boot` / `zx279133_phy_initialized` 并 `return 0`，保留告警日志继续 probe。
2. **驱动文件 hunk 行数修正**：内嵌 `pcie-zx279133.c` 的 hunk 头由 `@@ -0,0 +1,1693 @@` 改为 `@@ -0,0 +1,1699 @@`
   - 上游少算 6 行，apply 后驱动文件最后一行 `device_initcall(zx279133_pcie_init);` 被截掉，编译出的 `pcie-zx279133.o` 是空对象 → PCIe 不枚举 → MT7916 双 HIF 不出现 → **固件能进系统但没有 Wi-Fi**。
   - 改为 1699 后该行保留，`zx279133_pcie_probe` 等符号和 `PLL failed to lock` 字符串都在 `vmlinux` 里，两路 PCIe（`14c3:7906` / `14c3:790a`）正常枚举。

已在 `8c7d5d7d8e`（Linux 7.3.10）与后续 master 实机验证：补丁后进入系统，两路 `PCIe Gen.2 x1 link up`、MT7916 WOE 0-CPU offload armed、Wi-Fi AP（2.4G + 5G）正常。若上游将来真正修复该检测逻辑，删除本补丁即可。

## 本地编译

```bash
# 与云编译保持一致：拉上游 master 并打本地补丁
git init ZWRT && cd ZWRT
git remote add origin https://github.com/fxfall/ZWRT.git
git fetch --depth 1 origin master
git checkout -f FETCH_HEAD
git apply /path/to/ZTE_G7615_CT/patches/g7615-pcie-pll-ready-quirk.patch

# 把上面「编译配置」整段写入 .config，然后：
./scripts/feeds update -a && ./scripts/feeds install -a
make defconfig
# 可选：核对关键项（与 workflow 校验一致）
grep -E '^CONFIG_(TARGET_zte_zx279132_DEVICE_zte_g7615|PACKAGE_(kmod-(mt7915e|nft-queue|veth)|zmeshd|adb|python3-requests)|KERNEL_DEBUG_INFO_BTF)=' .config
make -j$(nproc)
```

也可以在 Ubuntu 上用仓库里的 `scripts/sync-zwrt-g7615.sh` 先同步上游并打入补丁，再按上面写入 `.config`。宿主机需要 `dwarves`/`pahole`（生成 BTF 用，CI 已安装）。

依赖包清单见上游 README 的「编译指南」。

## 注意

- G7615 在上游标记为**测试阶段、未实机验证**，刷机前先确认自己的分区方案和救砖手段。
- 本仓库只是编译壳子；机型支持、驱动、PON 校准等问题的上游在 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)，提 Issue 请提给上游。
- 固件带 honk 运行所需的 BTF/BPF 内核与依赖包，但**不含 honk 本体及 daeuniverse 软件源配置**；honk 需刷机后通过 daeuniverse 源安装（或自行把公钥/源/安装脚本加入 `files/` overlay）。
- 固件带 `adb` / `python3` / `python3-requests` / USB 驱动，但**不含 USB 短信转发程序**（`sms_.py` 等），需要自行放置并通过 init 脚本托管。
