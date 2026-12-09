# ZTE_G7615_CT

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 云编译中兴 ZXHN G7615（电信版 / ZX279132）ImmortalWrt 固件，支持 NPU 硬件转发、10G PON 及 MT7916 Wi-Fi 6。

本仓库**不含 OpenWrt 源码**，只放 GitHub Actions 配置。每次构建从上游 `fxfall/ZWRT` 拉取 `master` 最新代码，只编 G7615 一个机型。

## 云编译

工作流：[`.github/workflows/build-g7615.yml`](.github/workflows/build-g7615.yml)

**触发方式**

- 手动：`Actions` → `Build ZTE G7615 Firmware` → `Run workflow`
- 推送本工作流文件时自动触发一次

**手动触发的三个选项**

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `upstream_ref` | 空（= master） | 临时锁定上游分支 / tag / commit，用来躲开上游刚推的坏提交 |
| `with_wifi` | 关闭 | 追加 MT7916 的 `mt76` 开源驱动（`kmod-mt7915e` + 固件 + `wpad-openssl`） |
| `upload_release` | 开启 | 构建成功后自动建 GitHub Release，方便免登录下载 |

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

完整 ImmortalWrt + Linux 7.3 内核 + NPU 驱动，GitHub 4 核 runner 上通常 2～4 小时，工作流超时上限设 350 分钟。失败时会额外上传 `build.log` 方便定位。

## 本地编译

```bash
git clone --depth 1 https://github.com/fxfall/ZWRT.git
cd ZWRT
cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615=y
EOF
./scripts/feeds update -a && ./scripts/feeds install -a
make defconfig && make -j$(nproc)
```

依赖包清单见上游 README 的「编译指南」。

## 注意

- G7615 在上游标记为**测试阶段、未实机验证**，刷机前先确认自己的分区方案和救砖手段。
- 本仓库只是编译壳子；机型支持、驱动、PON 校准等问题的上游在 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)，提 Issue 请提给上游。
