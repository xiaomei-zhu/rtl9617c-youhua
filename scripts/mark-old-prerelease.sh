#!/usr/bin/env bash
# ================================================================
# mark-old-prerelease.sh —— 标记旧 Release 为预发布，并清理超期固件
# 运行时机：新 Release 上传成功之后
# 效果：
#   - 本次最新 Release = 正式版（醒目）
#   - 近 RELEASE_MAX_AGE_DAYS 天内的历史版本 = 预发布（保留可下载）
#   - 超过 RELEASE_MAX_AGE_DAYS 天的旧版本 = 删除 Release + 对应 tag（释放存储）
#   - 每个机型至少保留最新一条，避免删空
#
# 用法：MARK_PREFIX='rtl9617c-youhua-pt1500-h10' \
#       KEEP_TAG='rtl9617c-youhua-pt1500-h10-20261207-1745' \
#       RELEASE_MAX_AGE_DAYS=7 \
#       bash scripts/mark-old-prerelease.sh
# ================================================================
set -uo pipefail

PREFIX="${MARK_PREFIX:?需要 MARK_PREFIX}"
KEEP_TAG="${KEEP_TAG:?需要 KEEP_TAG}"
MAX_AGE_DAYS="${RELEASE_MAX_AGE_DAYS:-7}"
MAX_AGE_SEC=$((MAX_AGE_DAYS * 86400))

if [ -z "${GITHUB_TOKEN:-}" ]; then
  echo "::warning::GITHUB_TOKEN 未设置，跳过旧版标记与清理"
  exit 0
fi

API="https://api.github.com/repos/${GITHUB_REPOSITORY}"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

# 分页收集同机型的所有 Release（id / tag / 发布时间 / 是否预发布）
page=1
while :; do
  resp=$(curl -s --max-time 30 -H "Authorization: token ${GITHUB_TOKEN}" \
    -H "Accept: application/vnd.github+json" \
    "${API}/releases?per_page=100&page=${page}")
  [ -z "$resp" ] && break
  count=$(printf '%s' "$resp" | jq -r 'length' 2>/dev/null || echo 0)
  [ "$count" = "0" ] && break
  printf '%s' "$resp" | jq -r --arg p "$PREFIX" \
    '.[] | select(.tag_name | startswith($p)) | [.id, .tag_name, (.published_at // .created_at), (.prerelease | tostring)] | @tsv' \
    >> "$TMP" 2>/dev/null
  [ "$count" -lt 100 ] && break
  page=$((page + 1))
done

NOW=$(date -u +%s)
rank=0
deleted=0
marked=0
# 按发布时间倒序；第 1 条为该机型最新 Release，永不删除
while IFS=$'\t' read -r rid tag published is_pre; do
  [ -z "${rid:-}" ] && continue
  rank=$((rank + 1))
  if [ "$tag" = "$KEEP_TAG" ] || [ "$rank" -eq 1 ]; then
    continue
  fi

  ts=$(date -u -d "$published" +%s 2>/dev/null || echo "$NOW")
  age=$((NOW - ts))
  if [ "$age" -gt "$MAX_AGE_SEC" ]; then
    code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -X DELETE \
      -H "Authorization: token ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "${API}/releases/${rid}")
    echo "  删除超期 Release ${tag} (${rid}): HTTP ${code}"
    [ "$code" = "204" ] && deleted=$((deleted + 1))
    tcode=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -X DELETE \
      -H "Authorization: token ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "${API}/git/refs/tags/${tag}")
    echo "  删除对应 tag ${tag}: HTTP ${tcode}"
    continue
  fi

  if [ "$is_pre" != "true" ]; then
    code=$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' -X PATCH \
      -H "Authorization: token ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "${API}/releases/${rid}" -d '{"prerelease":true}')
    echo "  标记旧 Release ${tag} 为预发布: HTTP ${code}"
    [ "$code" = "200" ] && marked=$((marked + 1))
  fi
done < <(sort -k3,3r "$TMP")

echo "旧版处理完成（前缀 ${PREFIX}，保留 ${KEEP_TAG}，超 ${MAX_AGE_DAYS} 天删除 ${deleted} 条，标记预发布 ${marked} 条）"
