# ZTE_G7615_CT

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 云编译中兴 ZXHN G7615（电信版 / ZX279132）ImmortalWrt 固件，支持 NPU 硬件转发、10G PON 及 MT7916 Wi-Fi 6。

本仓库**不含 OpenWrt 源码**，只放 GitHub Actions 配置。每次构建从上游 `fxfall/ZWRT` 拉取 workflow 里 `UPSTREAM_REF` 锁定的稳定节点，只编 G7615 一个机型。

> **当前锁定**：`3c655204b65b22cab00daff063de5fbd6e5c1587`（Linux 7.3.9，2026-12-19，741 初版）。原因：上游 `next` 的 7.3.10 自 `a5050e60f9` 起的 NPU 大改在 G7615 V1 上启动到 SE 表初始化后挂死、60s watchdog 复位；该节点是经实机验证可正常进系统的最新版本，与 `master`（7.3.8）相差不大。想临时试别的版本，手动触发时填 `upstream_ref`；要长期切换则改 workflow 的 `UPSTREAM_REF` 一行。

## 云编译

工作流：[`.github/workflows/build-g7615.yml`](.github/workflows/build-g7615.yml)

**触发方式**

- **定时自动构建**：每 8 小时构建一次（`cron: '37 */8 * * *'`，UTC 00:37 / 08:37 / 16:37，对应北京时间 08:37 / 16:37 / 次日 00:37）。每次都按锁定的上游节点完整编译，并自动发布 GitHub Release；锁定节点不变时也会照常重编一遍。
- 手动：`Actions` → `Build ZTE G7615 Firmware` → `Run workflow`（无条件编译）
- 推送本工作流文件时自动触发一次（用于验证配置改动），这次构建同样会发 Release
- 每次构建成功后会把本次上游 SHA 写回 `.github/upstream-sha` 并由 bot 提交，仅作记录；用的是 `GITHUB_TOKEN`，不会递归触发工作流。

> **为什么是定时而不实时**：上游 `fxfall/ZWRT` 不在我们控制下，没法给它挂 webhook / `repository_dispatch`，所以只能定时按锁定的节点编译；实际开始时间取决于 GitHub schedule 排队延迟（通常几分钟到几十分钟）。
>
> 另一个 GitHub 的限制：仓库连续 60 天无任何活动时，schedule 会被自动停用，偶尔手动触发一次即可保活。

**手动触发的三个选项**

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `upstream_ref` | 空（= 锁定的 7.3.9 稳定节点） | 临时覆盖上游分支 / tag / commit，用来试新版本或躲开刚推的坏提交 |
| `with_wifi` | 关闭 | 追加 MT7916 的 `mt76` 开源驱动（`kmod-mt7915e` + 固件 + `wpad-openssl`） |
| `upload_release` | 开启 | 手动触发时按勾选决定是否建 Release；定时 / 推送 workflow 触发的构建一律自动建 |

**编译配置（固定不变）**

```
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615=y
CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y
```

`make defconfig` 之后会硬校验 `kmod-zte-npu`、`kmod-zte-npu-pon`、`zte-pon-tools`、`kmod-zte-direct-ge` 都在，同时确认没有误开 `CONFIG_TARGET_MULTI_PROFILE`（那会把全部机型都编一遍）。

**产物**

`bin/targets/zte/zx279133/` 下两个文件：

| 文件 | 用途 |
| --- | --- |
| `*-squashfs-sysupgrade.bin` | 刷机包（tar + fwtool metadata），可落到闪存 |
| `*-initramfs-kernel.itb` | 内存引导镜像，RAM 启动、重启即丢，用于先试跑或救砖 |

> 上游 README 与 `docs/README.md` 仍写着 G7615「暂仅产出 `initramfs.itb`」，但代码在 **#139（2026-12-09）** 已经恢复了 `sysupgrade.bin` 生成，只是文档没同步。工作流两种产物都收，并校验 sysupgrade 包里含 `CONTROL` / `kernel` / `root`、rootfs 为 squashfs，以及 FIT 里的 `conf@132SG` 节点。

产物会同时出现在：Actions 运行页的 Artifacts（保留 30 天）、以及构建成功后的 Releases。

**耗时与资源**

完整 ImmortalWrt + Linux 7.3 内核 + NPU 驱动，GitHub 4 核 runner 上通常 2～4 小时，工作流超时上限设 350 分钟。定时构建每 8 小时一次，一天 3 次；失败时会额外上传 `build.log` 方便定位。想改间隔只需要改 workflow 里 `schedule` 的 cron 一行。

## 本地编译

```bash
# 与云编译保持一致：拉同一个锁定节点
git init ZWRT && cd ZWRT
git remote add origin https://github.com/fxfall/ZWRT.git
git fetch --depth 1 origin 3c655204b65b22cab00daff063de5fbd6e5c1587
git checkout -f FETCH_HEAD
cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615=y
CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y
EOF
./scripts/feeds update -a && ./scripts/feeds install -a
make defconfig && make -j$(nproc)
```

依赖包清单见上游 README 的「编译指南」。

## 注意

- G7615 在上游标记为**测试阶段、未实机验证**，刷机前先确认自己的分区方案和救砖手段。
- 本仓库只是编译壳子；机型支持、驱动、PON 校准等问题的上游在 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)，提 Issue 请提给上游。
