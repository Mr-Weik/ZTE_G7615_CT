#!/usr/bin/env bash
# sync-zwrt-g7615.sh
# 用途：把本机 ~/ZWRT 无条件恢复到云端 (fxfall/ZWRT master) 的干净状态，
#       然后按条件打入云端仓库 ZTE_G7615_CT 里的 G7615 V1 本地 quirk 补丁。
#
# 幂等：每次执行都先 git reset --hard + git clean -fd，清掉上次可能打入的补丁，
#       再重新判断；无论当前处于 detached / 其他分支 / 已改补丁，都能直接跑。
#
# 判定规则：
#   - 上游 target/linux/zte/patches-7.3/242-pci-zx279133-pcie.patch 未变更（blob 匹配预期）
#     且 git apply --check 通过 -> 打入补丁
#   - 上游已修改该文件，或补丁已不适用（上游已修复） -> 跳过补丁，仅保留远端原样
#
# 用法：
#   bash ~/sync-zwrt-g7615.sh
#   ZWRT_DIR=/path/to/ZWRT bash ~/sync-zwrt-g7615.sh

set -euo pipefail

ZWRT_DIR="${ZWRT_DIR:-$HOME/ZWRT}"
UPSTREAM_REMOTE="${UPSTREAM_REMOTE:-origin}"
UPSTREAM_REF="${UPSTREAM_REF:-master}"
LOCAL_BRANCH="${LOCAL_BRANCH:-master}"

CLOUD_PATCH_URL="${CLOUD_PATCH_URL:-https://raw.githubusercontent.com/Mr-Weik/ZTE_G7615_CT/main/patches/g7615-pcie-pll-ready-quirk.patch}"
CACHE_PATCH="${CACHE_PATCH:-$HOME/.cache/g7615-pcie-pll-ready-quirk.patch}"

TARGET='target/linux/zte/patches-7.3/242-pci-zx279133-pcie.patch'
# 已验证可打入本地 quirk 的上游目标文件 blob（fxfall/ZWRT master 当前版本）
EXPECTED_BLOB="${EXPECTED_BLOB:-d383d802a25f15dd14d4f9758f56cd2d69ca62b6}"

cd "$ZWRT_DIR"

echo "============================================================"
echo " ZWRT 本地同步 + G7615 条件补丁脚本"
echo " 仓库: $ZWRT_DIR"
echo " 上游: ${UPSTREAM_REMOTE}/${UPSTREAM_REF}"
echo "============================================================"

# ------------------------------------------------------------------
# 1. 无条件恢复到远端状态（清掉任何本地改动、detached HEAD、旧补丁）
#    注意：git clean -fd 不清 .gitignore 里的 .config / dl / build_dir /
#    staging_dir / feeds / bin / tmp / logs / package/feeds，构建缓存不受影响。
# ------------------------------------------------------------------
echo "==> [1/5] 强制恢复到 ${UPSTREAM_REMOTE}/${UPSTREAM_REF} 干净状态"
git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_REF"
git reset --hard "${UPSTREAM_REMOTE}/${UPSTREAM_REF}"
git checkout -B "$LOCAL_BRANCH" "${UPSTREAM_REMOTE}/${UPSTREAM_REF}"
git reset --hard "${UPSTREAM_REMOTE}/${UPSTREAM_REF}"
git clean -fd
UPSTREAM_SHA="$(git rev-parse HEAD)"
echo "    HEAD: $UPSTREAM_SHA"

# ------------------------------------------------------------------
# 2. 从云端编译仓库获取 quirk 补丁（失败时用上次缓存）
# ------------------------------------------------------------------
echo "==> [2/5] 获取云端 quirk 补丁"
mkdir -p "$(dirname "$CACHE_PATCH")"
if curl -fsSL --retry 3 --connect-timeout 10 "$CLOUD_PATCH_URL" -o "${CACHE_PATCH}.tmp"; then
    mv -f "${CACHE_PATCH}.tmp" "$CACHE_PATCH"
    echo "    来源: 云端最新"
else
    rm -f "${CACHE_PATCH}.tmp"
    if [[ -f "$CACHE_PATCH" ]]; then
        echo "    WARN: 云端拉取失败，使用本地缓存 $CACHE_PATCH"
    else
        echo "    ERROR: 云端补丁拉取失败且无缓存: $CLOUD_PATCH_URL" >&2
        exit 1
    fi
fi
echo "    补丁: $CACHE_PATCH ($(sha256sum "$CACHE_PATCH" | cut -c1-12)...)"

# ------------------------------------------------------------------
# 3. 检查上游目标文件是否符合预期（没变才打补丁）
# ------------------------------------------------------------------
echo "==> [3/5] 检查上游 ${TARGET}"
ACTUAL_BLOB="$(git rev-parse "HEAD:${TARGET}")"
echo "    预期 blob: $EXPECTED_BLOB"
echo "    实际 blob: $ACTUAL_BLOB"

if [[ "$ACTUAL_BLOB" != "$EXPECTED_BLOB" ]]; then
    echo "    >>> 上游已修改该文件，按约定【不打入】本地 quirk 补丁。"
    echo "    >>> 请人工检查上游是否已修复 PLL_READY 误判，再决定是否更新补丁/预期 blob。"
    echo "    当前工作区 = 上游原样（干净）。"
    git status -sb
    exit 0
fi

# ------------------------------------------------------------------
# 4. 校验并打入补丁
# ------------------------------------------------------------------
echo "==> [4/5] 校验并打入补丁"
if git apply --check "$CACHE_PATCH"; then
    git apply "$CACHE_PATCH"
    echo "    >>> 补丁已打入。"
    if ! grep -q '^@@ -0,0 +1,1698 @@' "$TARGET"; then
        echo "    ERROR: 打补丁后 hunk 行数校验失败" >&2
        exit 1
    fi
    if ! grep -A10 'aborting before CSR/DBI access' "$TARGET" | grep -q '^+	return 0;'; then
        echo "    ERROR: 打补丁后 return 0 校验失败" >&2
        exit 1
    fi
    echo "    校验通过：PHY PLL_READY 超时不再中止 PCIe probe。"
else
    echo "    >>> git apply --check 未通过，按约定【不打入】补丁（上游可能已自行修复）。"
    echo "    当前工作区 = 上游原样（干净）。"
    git status -sb
    exit 0
fi

# ------------------------------------------------------------------
# 5. 汇总
# ------------------------------------------------------------------
echo "==> [5/5] 当前状态"
git status -sb
git diff --stat
echo "    上游 commit: $UPSTREAM_SHA"
echo "    本地补丁已生效，可以直接 make clean && make defconfig && make -j\$(nproc)"
