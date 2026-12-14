#!/bin/bash
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: 自定义插件 (在 feeds update 之后、feeds install 之前执行)
#
# 为什么在这个时机:
#   - 必须在 feeds update -a 之后: 否则 packages feed 会把 OpenAppFilter 目录重新拉回覆盖
#   - 必须在 feeds install -a 之前: 否则删除 OpenAppFilter 会残留 package/feeds 下的旧符号链接
#
set -e

# 用户列表: luci-app-oaf-lite (自包含 C 采样器 + LuCI 页面)
# 已迁移到新版插件: 不再 clone OpenAppFilter、不编 oaf.ko/appfilter/oafd。
# L7 标签靠抓流首包 (TLS SNI / HTTP Host / QUIC / DNS), 字节数靠 conntrack
# 差分 + MTK HNAT 连接计数回写。这里把仓库自带的 package/luci-app-oaf-lite
# 放进源码树, 由 make 编译出 /usr/bin/oaf-lite。
echo "==== [diy-part2] 用户列表: 装入 luci-app-oaf-lite (不再编 oaf.ko / appfilter / oafd) ===="
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)"
# 旧内核套件与官方界面残留一律清掉, 避免与本地包同名冲突
find . -type d \( -name "OpenAppFilter" -o -name "luci-app-oaf" -o -name "open-app-filter" \) \
	-exec rm -rf {} + 2>/dev/null || true
rm -rf package/feeds/*/luci-app-oaf package/feeds/*/OpenAppFilter
PKG_SRC="$REPO_ROOT/package/luci-app-oaf-lite"
if [ ! -f "$PKG_SRC/Makefile" ] || [ -z "$(ls -A "$PKG_SRC/src" 2>/dev/null)" ]; then
  echo "    ❌ 缺少 package/luci-app-oaf-lite (Makefile 或 src/ 为空): $PKG_SRC"; exit 1
fi
rm -rf package/luci-app-oaf-lite
cp -a "$PKG_SRC" package/luci-app-oaf-lite
echo "    ✅ package/luci-app-oaf-lite ($(ls package/luci-app-oaf-lite/src/*.c 2>/dev/null | wc -l) 个 .c 源文件)"
grep -m1 '^PKG_VERSION' package/luci-app-oaf-lite/Makefile | sed 's/^/       /'

echo "==== [diy-part2] 检查 S20P 2.5G 口 LED 配置 (6.6 源码已原生修复) ===="
# padavanonly 6.6 的 target/linux/mediatek/dts/mt7986a-supergateway-s20p.dts
# 中 realtek,led-act-select 已是 0x321b (modeA + 400ms/12.5%/60ms + 10M LPI),
# 不需要 25.12/6.12 内核的 734 补丁。这里只校验, 不再改 DTS/打补丁。
LED_DTS="target/linux/mediatek/dts/mt7986a-supergateway-s20p.dts"
if [ -f "$LED_DTS" ]; then
  if grep -q 'realtek,led-act-select = <0x321b>' "$LED_DTS"; then
    echo "    ✅ DTS 已含 0x321b LED 配置, 无需补丁"
  else
    echo "    [警告] DTS 中未找到 0x321b, 请检查 2.5G 口 LED"
  fi
else
  echo "    [警告] 未找到 $LED_DTS, 跳过 LED 检查"
fi

echo "==== [diy-part2] 默认管理 IP 改为 192.168.6.1 ===="
CONFIG_GEN="package/base-files/files/bin/config_generate"
if [ -f "$CONFIG_GEN" ]; then
  sed -i 's/192\.168\.1\.1/192.168.6.1/g' "$CONFIG_GEN"
  grep -q '192.168.6.1' "$CONFIG_GEN" && echo "    默认 IP 已改为 192.168.6.1" || echo "    [警告] 替换失败"
else
  echo "    [警告] 未找到 $CONFIG_GEN, 跳过"
fi

echo "==== [diy-part2] argon: 拉取最新主题 + 主题设置 (v3.1.1) ===="
# v3.x 起「Argon 主题设置」已并入主题包(同一 Makefile, LUCI_BASENAME=argon-config),
# 因此只需一份源码; 另外把 compat/ 下的 luci-app-argon-config 空壳兼容包放进 package/,
# 保证 .config 里历史的 CONFIG_PACKAGE_luci-app-argon-config=y 仍能解析。
# 注意: 必须先清掉 feeds/源码里自带的旧版 argon, 否则同名包重复会导致编译失败。
# 升级主题版本时只改 ARGON_REF 即可。
ARGON_REPO=https://github.com/jerrykuku/luci-theme-argon
ARGON_REF=v3.1.1
rm -rf package/luci-theme-argon package/luci-app-argon-config
find ./feeds ./package -maxdepth 4 -type d \
  \( -name "luci-theme-argon*" -o -name "luci-app-argon-config*" \) \
  -exec rm -rf {} + 2>/dev/null || true
# feeds install 生成的符号链接指向已删除的旧目录, 一并清掉(rm 只删链接本身)
find ./package/feeds -maxdepth 3 \
  \( -name "luci-theme-argon*" -o -name "luci-app-argon-config*" \) \
  -exec rm -rf {} + 2>/dev/null || true
git clone --depth 1 -b "$ARGON_REF" "$ARGON_REPO" package/luci-theme-argon
if [ -d package/luci-theme-argon/compat/luci-app-argon-config ]; then
  cp -a package/luci-theme-argon/compat/luci-app-argon-config package/luci-app-argon-config
  echo "    已放入 luci-app-argon-config 兼容包"
fi
echo "    argon 版本: $ARGON_REF / $(grep -m1 '^PKG_VERSION' package/luci-theme-argon/Makefile)"

echo "==== [diy-part2] argon 默认值: 登录页「居中卡片」+ 壁纸来源 Bing ===="
# 主题包自带 /etc/config/argon(conffile) 与 /etc/uci-defaults/30_luci-theme-argon,
# 两处都要改: 前者决定新装固件的初值, 后者在配置缺项时补默认(只会补缺, 不覆盖已有值)。
ARGON_CFG=package/luci-theme-argon/root/etc/config/argon
ARGON_DEF=package/luci-theme-argon/root/etc/uci-defaults/30_luci-theme-argon
if [ -f "$ARGON_CFG" ]; then
  sed -i \
    -e "s/^\([[:space:]]*option login_style\).*/\1 'centered'/" \
    -e "s/^\([[:space:]]*option online_wallpaper\).*/\1 'bing'/" \
    "$ARGON_CFG"
  echo "    config: $(grep -E 'login_style|online_wallpaper' "$ARGON_CFG" | tr -d '\t' | tr '\n' ' ')"
else
  echo "    [警告] 未找到 $ARGON_CFG"
fi
if [ -f "$ARGON_DEF" ]; then
  sed -i \
    -e 's/^login_style classic$/login_style centered/' \
    -e 's/^online_wallpaper none$/online_wallpaper bing/' \
    "$ARGON_DEF"
  echo "    uci-defaults: $(grep -E '^(login_style|online_wallpaper) ' "$ARGON_DEF" | tr '\n' ' ')"
else
  echo "    [警告] 未找到 $ARGON_DEF"
fi

echo "==== [diy-part2] argon 主题: 追加防火墙表格样式 ===="
# 目的: 防火墙「区域」表格在 argon v3 下徽标被拉成整列宽色条、顶到单元格边缘,
#       桌面宽度下还原真实表格并留出底部间距。
# 做法: 构建时把样式追加进 argon 主题 cascade.css, 带 '==== s20p:' 标记幂等(重复执行会跳过)。
CR_CSS_MARK='==== s20p:'
CR_THEME_CSS=$(find feeds package -path '*argon*' -name cascade.css -type f 2>/dev/null || true)
if [ -n "$CR_THEME_CSS" ]; then
  for f in $CR_THEME_CSS; do
    if grep -q "$CR_CSS_MARK" "$f"; then
      echo "    已存在, 跳过: $f"
    else
      cat >> "$f" <<'CR_CUSTOM_CSS'
/* ==== s20p: 防火墙「区域」表格排版修正 (begin) ==== */
/* 1) 区域徽标被主题拉成整列宽的色条、wan 与 ACCEPT 徽标分散到列尾并顶到单元格边缘，
      改为紧凑徽标并左对齐: [lan] ⇒ [wan] / [ACCEPT all others] */
#cbi-firewall-zone .zone-forwards {
	display: flex;
	align-items: center;
	justify-content: flex-start;
	gap: .45rem;
}
#cbi-firewall-zone .zone-forwards > span {
	flex: 0 0 auto;
}
#cbi-firewall-zone .zone-src,
#cbi-firewall-zone .zone-dest {
	display: flex;
	flex-direction: column;
	align-items: flex-start;
	gap: .2rem;
	flex: 0 0 auto;
	min-width: 0;
}
#cbi-firewall-zone .zonebadge {
	display: inline-block;
	width: auto;
	max-width: 100%;
	white-space: nowrap;
	padding: .1rem .55rem;
	border-radius: 6px;
	line-height: 1.5;
	font-size: 90%;
	text-align: center;
}
#cbi-firewall-zone .table > thead > tr > th:first-child {
	text-align: left;
	padding-left: 1.25rem;
}

/* 2) 桌面宽度下区域表恢复成真实表格：主题的 .table{display:block} 会把表格拆成
      独立的 thead / tbody 匿名表格，列宽各算各的；同时在窄窗口下 LuCI 会退化成
      卡片式（每行 250px 高、字段名重复显示），与上方「通用设置」区块风格不一致。 */
@media (min-width: 1100px) {
	#cbi-firewall-zone .table {
		display: table !important;
		width: 100% !important;
	}
	#cbi-firewall-zone .table > thead {
		display: table-header-group !important;
	}
	#cbi-firewall-zone .table > tbody {
		display: table-row-group !important;
	}
	#cbi-firewall-zone .table tr {
		display: table-row !important;
	}
	#cbi-firewall-zone .table th,
	#cbi-firewall-zone .table td {
		display: table-cell !important;
		width: auto !important;
		float: none !important;
	}
	#cbi-firewall-zone .table th::before,
	#cbi-firewall-zone .table td::before {
		content: none !important;
	}
}
/* ==== s20p: 防火墙「区域」表格排版修正 (end) ==== */

/* ==== s20p: 防火墙区块底部留白 (begin) ==== */
/* 区块内最后一行(如「转发」下拉、「流量卸载类型」)原本贴住卡片底边(gap=0),
   与行间 14px 的间距不协调, 统一补 1rem 下内边距。 */
#cbi-firewall-defaults > .cbi-section-node,
#cbi-firewall-zone > .cbi-section-node,
#cbi-firewall-forwarding > .cbi-section-node {
	padding-bottom: 1rem !important;
}
/* ==== s20p: 防火墙区块底部留白 (end) ==== */

CR_CUSTOM_CSS
      grep -q "$CR_CSS_MARK" "$f" \
        && echo "    追加完成: $f" || { echo "    [错误] 追加失败: $f"; exit 1; }
    fi
  done
else
  echo "    [警告] 未找到 argon cascade.css, 跳过"
fi

echo "==== [diy-part2] 修复 mt_wifi: delete_saeinstance_entry 缺少原型 ===="
# 上游 022-fix-saenguine.patch 在 mgmt_entrytb.c 中调用了 delete_saeinstance_entry(),
# 并在 security/sae.c 中定义了它, 但漏了在 sae.h 中声明原型。
# kernel 6.6 开启 -Werror=implicit-function-declaration, 会以隐式声明错误编译失败。
SAE_H="package/mtk/drivers/mt_wifi/src/mt_wifi/embedded/include/security/sae.h"
if [ -f "$SAE_H" ]; then
  if grep -q 'delete_saeinstance_entry' "$SAE_H"; then
    echo "    已含 delete_saeinstance_entry 原型, 跳过"
  else
    sed -i '/^VOID delete_sae_instance(/i VOID delete_saeinstance_entry(IN SAE_CFG *pSaeCfg, IN MAC_TABLE_ENTRY *pEntry);' "$SAE_H"
    grep -q 'delete_saeinstance_entry' "$SAE_H" \
      && echo "    已在 sae.h 补充 delete_saeinstance_entry 原型" \
      || { echo "    [错误] 补充原型失败"; exit 1; }
  fi
else
  echo "    [警告] 未找到 $SAE_H, 跳过 (请检查上游路径是否变化)"
fi

echo "==== [diy-part2] 完成 ===="
