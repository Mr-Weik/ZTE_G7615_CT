# ZTE_G7615_CT

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 云编译中兴 ZXHN G7615（电信版 / ZX279132）ImmortalWrt 固件，支持 NPU 硬件转发、10G PON 及 MT7916 Wi-Fi 6。

本仓库**不含 OpenWrt 源码**，只放 GitHub Actions 配置和本机的 G7615 修复补丁。每次构建从上游 `fxfall/ZWRT` 的 `master` 拉取最新代码，打上 `patches/g7615-pcie-pll-ready-quirk.patch` 后，只编 G7615 一个机型。

> **不再锁定旧节点**：之前锁定 `3c655204b6`（Linux 7.3.9），是因为误以为 `a5050e60f9` 起的 NPU 大改导致 G7615 挂死。实机二分确认真正原因是 `75ec9d63e1` 在 `242-pci-zx279133-pcie.patch` 里把 `PHY+0x1dc` 的 `PLL_READY` 超时从 warning 改成致命 `return -ETIMEDOUT`，而本机 G7615 V1（VID=141）的该位始终为 0，尽管 U-Boot 已完成 SerDes 初始化、两路 PCIe Gen2 x1 和双 MT7916 HIF 全部正常。本地补丁恢复为「超时仅告警、不中止 probe」，已在最新 `master`（`8c7d5d7d8e` / 7.3.10）实机验证可进系统且 Wi-Fi 正常。上游现在只剩 `master` 一个分支，直接跟随即可。想临时试别的版本，手动触发时填 `upstream_ref`；要长期固定则改 workflow 的 `UPSTREAM_REF` 一行。

## 云编译

工作流：[`.github/workflows/build-g7615.yml`](.github/workflows/build-g7615.yml)

**触发方式**

- **定时自动构建**：每 8 小时构建一次（`cron: '37 */8 * * *'`，UTC 00:37 / 08:37 / 16:37，对应北京时间 08:37 / 16:37 / 次日 00:37）。每次都按上游 `master` 最新代码完整编译并打本地补丁，自动发布 GitHub Release；代码未变时也会照常重编一遍。
- 手动：`Actions` → `Build ZTE G7615 Firmware` → `Run workflow`（无条件编译）
- 推送本工作流文件或 `patches/` 下补丁时自动触发一次（用于验证配置改动），这次构建同样会发 Release
- 每次构建成功后会把本次上游 SHA 写回 `.github/upstream-sha` 并由 bot 提交，仅作记录；用的是 `GITHUB_TOKEN`，不会递归触发工作流。

> **为什么是定时而不实时**：上游 `fxfall/ZWRT` 不在我们控制下，没法给它挂 webhook / `repository_dispatch`，所以只能定时按锁定的节点编译；实际开始时间取决于 GitHub schedule 排队延迟（通常几分钟到几十分钟）。
>
> 另一个 GitHub 的限制：仓库连续 60 天无任何活动时，schedule 会被自动停用，偶尔手动触发一次即可保活。

**手动触发的三个选项**

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `upstream_ref` | 空（= 跟随上游 `master` 最新） | 临时覆盖上游分支 / tag / commit，用来试新版本或躲开刚推的坏提交 |
| `with_wifi` | 关闭 | 追加 MT7916 的 `mt76` 开源驱动（`kmod-mt7915e` + 固件 + `wpad-openssl`）；当前上游 `master` 的 `zte_g7615` 已默认内置这些包，此开关主要给旧版本/变体用 |
| `upload_release` | 开启 | 手动触发时按勾选决定是否建 Release；定时 / 推送 workflow 触发的构建一律自动建 |

**编译配置（固定不变）**

```
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279132=y
CONFIG_TARGET_zte_zx279132_DEVICE_zte_g7615=y
CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y
```

`make defconfig` 之后会硬校验 `CONFIG_TARGET_zte_zx279132_DEVICE_zte_g7615` 以及 `kmod-nnp`、`zte-core`、`zte-pon-tools`、`kmod-zte-nnp-wed`、`kmod-mt7915e` 都在，同时确认没有误开 `CONFIG_TARGET_MULTI_PROFILE`（那会把全部机型都编一遍）。

**产物**

`bin/targets/zte/zx279132/` 下两个文件：

| 文件 | 用途 |
| --- | --- |
| `*-squashfs-sysupgrade.bin` | 刷机包（tar + fwtool metadata），可落到闪存 |
| `*-initramfs-kernel.itb` | 内存引导镜像，RAM 启动、重启即丢，用于先试跑或救砖 |

> 上游 README 与 `docs/README.md` 仍写着 G7615「暂仅产出 `initramfs.itb`」，但代码在 **#139（2026-12-09）** 已经恢复了 `sysupgrade.bin` 生成，只是文档没同步。工作流两种产物都收，并校验 sysupgrade 包里含 `CONTROL` / `kernel` / `root`、rootfs 为 squashfs，以及 FIT 里的 `conf@132SG` 节点。

产物会同时出现在：Actions 运行页的 Artifacts（保留 30 天）、以及构建成功后的 Releases。

**耗时与资源**

完整 ImmortalWrt + Linux 7.3 内核 + NPU 驱动，GitHub 4 核 runner 上通常 2～4 小时，工作流超时上限设 350 分钟。定时构建每 8 小时一次，一天 3 次；失败时会额外上传 `build.log` 方便定位。想改间隔只需要改 workflow 里 `schedule` 的 cron 一行。

## 本地补丁（仅针对本机 G7615 V1）

`patches/g7615-pcie-pll-ready-quirk.patch` 改动 `target/linux/zte/patches-7.3/242-pci-zx279133-pcie.patch` 中 `zx279132_pcie_serdes_init_locked()` 的 PLL 超时处理：

- 上游 `75ec9d63e1` 起，三次 `PHY+0x1dc BIT(6)` 轮询失败会 `return -ETIMEDOUT` 中止 PCIe probe，导致 NPU 初始化卡死并触发 60s 看门狗复位。
- 本机 G7615 V1（VID=141）的 `PLL_READY` 位始终为 0（`phy1dc≈0x000e003c`），但 PCIe Gen2 x1 双链路和 MT7916 双 HIF 实际都能正常建链。
- 补丁恢复 `75ec9d63e1` 之前的行为：超时后设置 `zx279133_phy_cold_boot` / `zx279133_phy_initialized` 并 `return 0`，保留告警日志继续 probe。

已在 `8c7d5d7d8e`（Linux 7.3.10）实机 `initramfs.itb` 验证：两路 `PCIe Gen.2 x1 link up`、`14c3:7906`/`14c3:790a` 枚举、MT7916 WOE 0-CPU offload armed、Wi-Fi AP 正常。若上游将来真正修复该检测逻辑，删除本补丁即可。

## 本地编译

```bash
# 与云编译保持一致：拉上游 master 并打本地补丁
git init ZWRT && cd ZWRT
git remote add origin https://github.com/fxfall/ZWRT.git
git fetch --depth 1 origin master
git checkout -f FETCH_HEAD
git apply /path/to/ZTE_G7615_CT/patches/g7615-pcie-pll-ready-quirk.patch
cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279132=y
CONFIG_TARGET_zte_zx279132_DEVICE_zte_g7615=y
CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y
EOF
./scripts/feeds update -a && ./scripts/feeds install -a
make defconfig && make -j$(nproc)
```

依赖包清单见上游 README 的「编译指南」。

## 注意

- G7615 在上游标记为**测试阶段、未实机验证**，刷机前先确认自己的分区方案和救砖手段。
- 本仓库只是编译壳子；机型支持、驱动、PON 校准等问题的上游在 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)，提 Issue 请提给上游。
