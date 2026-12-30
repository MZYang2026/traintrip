#!/bin/bash
# RailView 域名可用性速查
# 用法：bash 脚本/查域名可用性.sh trainview.app

DOMAIN="${1:-trainview.app}"
echo "═══════════════════════════════════════════════════════"
echo " 域名查询：$DOMAIN"
echo "═══════════════════════════════════════════════════════"

echo ""
echo "【1】DNS 查询（本地，可离线）"
NS=$(dig +short "$DOMAIN" NS 2>/dev/null | head -1)
A=$(dig +short "$DOMAIN" A 2>/dev/null | head -1)
if [ -n "$NS" ] || [ -n "$A" ]; then
  echo "  NS: ${NS:-无}"
  echo "  A : ${A:-无}"
  echo "  → ⚠️  已有 DNS 记录，很可能已被注册"
else
  echo "  → ✅ 无 DNS 记录，很可能未注册（但仍需在注册商确认）"
fi

echo ""
echo "【2】RDAP 权威查询（需联网）"
echo "  浏览器打开： https://rdap.org/domain/$DOMAIN"
echo "  解读：返回 404 = 未注册；返回域名详情 = 已注册"

echo ""
echo "【3】注册商搜索（最终确认）"
echo "  Cloudflare： https://dash.cloudflare.com → Register Domains"
echo "  Namecheap：  https://www.namecheap.com/domains/registration/results/?domain=$DOMAIN"
echo ""
echo "═══════════════════════════════════════════════════════"
echo " 提示：DNS 无记录 ≠ 一定未注册（可能已注册但未配置 DNS）"
echo "       最终以注册商搜索结果为准"
echo "═══════════════════════════════════════════════════════"
