#!/usr/bin/env bash
# 保留最近 N 次构建的 Release，删除更早的构建 Release 与 tag。
#
# Release tag 命名规则（见 Build-immortalwrt.yml 的 Upload Release 步骤）：
#   build-<run_id>-<device>
# 同一次构建（同一 run_id）的所有设备 Release 视为一组，整组保留或整组删除。
#
# 环境变量：
#   KEEP_BUILDS  保留的最近构建次数，默认 5（必须 >= 1）
#   GH_REPO      仓库，形如 owner/name（Actions 中由 github.repository 提供）
#   DRY_RUN      非空且不为 0 时只打印将删除的 Release，不实际删除
#   GH_TOKEN     调用 GitHub API 的凭证（必须能删除 Release）
#
# 只处理 tag 符合 ^build-<数字>- 的 Release；其它 Release 一律跳过，不碰。
set -euo pipefail

KEEP_BUILDS="${KEEP_BUILDS:-5}"
DRY_RUN="${DRY_RUN:-0}"

if [[ ! "$KEEP_BUILDS" =~ ^[0-9]+$ ]] || (( KEEP_BUILDS < 1 )); then
  echo "::error::KEEP_BUILDS 必须是 >= 1 的整数，当前为: $KEEP_BUILDS" >&2
  exit 1
fi
if [[ -z "${GH_REPO:-}" ]]; then
  echo "::error::GH_REPO 未设置（应为 owner/name）" >&2
  exit 1
fi

mapfile -t tags < <(gh api --paginate "repos/${GH_REPO}/releases?per_page=100" --jq '.[].tag_name')

# 收集出现过的构建 run_id
declare -A runs=()
for tag in "${tags[@]}"; do
  if [[ "$tag" =~ ^build-([0-9]+)- ]]; then
    runs["${BASH_REMATCH[1]}"]=1
  fi
done

if (( ${#runs[@]} == 0 )); then
  echo "未找到任何 build-* Release，无需清理"
  exit 0
fi

mapfile -t sorted < <(printf '%s\n' "${!runs[@]}" | sort -n -r)
echo "发现 ${#sorted[@]} 次构建（run_id 由新到旧: ${sorted[*]}），保留最近 ${KEEP_BUILDS} 次"

declare -A keep=()
for ((i = 0; i < KEEP_BUILDS && i < ${#sorted[@]}; i++)); do
  keep["${sorted[i]}"]=1
done

deleted=0
for tag in "${tags[@]}"; do
  if [[ ! "$tag" =~ ^build-([0-9]+)- ]]; then
    echo "跳过非构建 Release: $tag"
    continue
  fi
  if [[ -n "${keep[${BASH_REMATCH[1]}]:-}" ]]; then
    continue
  fi
  echo "删除 Release: $tag"
  if [[ "$DRY_RUN" != "0" ]]; then
    continue
  fi
  gh release delete "$tag" --yes --cleanup-tag
  deleted=$((deleted + 1))
done

if [[ "$DRY_RUN" != "0" ]]; then
  echo "DRY_RUN=$DRY_RUN：仅预览，未实际删除"
else
  echo "清理完成：删除 ${deleted} 个 Release"
fi
