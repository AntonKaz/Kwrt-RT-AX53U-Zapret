#!/bin/bash
set -e

shopt -s extglob

SHELL_FOLDER=$(dirname "$(readlink -f "$0")")

# Build the ordinary Zapret engine for this target; the full Manager UI
# is installed separately on first boot and manages this engine.
grep -q '^src-git zapret ' feeds.conf.default || echo 'src-git zapret https://github.com/remittor/zapret-openwrt.git;zap1' >> feeds.conf.default
./scripts/feeds update zapret
./scripts/feeds install -p zapret zapret


# Build QoSmate backend and bundle its LuCI frontend.
# Pin both upstream repositories to reviewed commits for reproducible builds.
QOSMATE_BACKEND="c5078438f8dbac8098f9d08125d4bfdc789d1ac2"
QOSMATE_FRONTEND="11c6e64f81b1ea83ed1ce45b253535e67f9a30e5"
git clone https://github.com/hudra0/qosmate.git package/qosmate
git -C package/qosmate checkout --detach "$QOSMATE_BACKEND"
git clone https://github.com/hudra0/luci-app-qosmate.git /tmp/luci-app-qosmate
git -C /tmp/luci-app-qosmate checkout --detach "$QOSMATE_FRONTEND"
mkdir -p files/www/luci-static/resources/view/qosmate
cp -a /tmp/luci-app-qosmate/htdocs/luci-static/resources/view/*.js files/www/luci-static/resources/view/qosmate/
cp -a /tmp/luci-app-qosmate/root/. files/
rm -rf /tmp/luci-app-qosmate
test -s package/qosmate/Makefile
test -s files/www/luci-static/resources/view/qosmate/settings.js
test -s files/usr/share/luci/menu.d/luci-app-qosmate.json
test -s files/usr/libexec/rpcd/luci.qosmate
test -s files/usr/libexec/rpcd/luci.qosmate_stats
test -s files/usr/share/rpcd/acl.d/luci-app-qosmate.json
chmod 0755 files/usr/libexec/rpcd/luci.qosmate files/usr/libexec/rpcd/luci.qosmate_stats

# Build the ASUSWRT-inspired AeroWRT theme from a pinned upstream revision.
THEME_TMP="$(mktemp -d)"
git init "$THEME_TMP/aerowrt"
git -C "$THEME_TMP/aerowrt" remote add origin https://github.com/stevenke1981/openwrt-asus-theme.git
git -C "$THEME_TMP/aerowrt" fetch --depth 1 origin 315b674ef1f7757f79d0f20ca756cf7774cb0041
git -C "$THEME_TMP/aerowrt" checkout --detach FETCH_HEAD
rm -rf package/luci-theme-aerowrt
mkdir -p package/luci-theme-aerowrt
cp -a "$THEME_TMP/aerowrt/." package/luci-theme-aerowrt/
rm -rf package/luci-theme-aerowrt/.git
rm -rf "$THEME_TMP"

# Embed the full Zapret Manager installer from a pinned upstream revision.
# First boot installs it in persistent light mode: UI pages in RAM, compressed
# UI archive and backend on flash. No manual SSH installation is required.
ZM_DIR="files/usr/share/zapret-manager"
mkdir -p "$ZM_DIR"
ZM_URL="https://raw.githubusercontent.com/StressOzz/Zapret-Manager/0d6d7306cd8f5609dbef3ab6d3163a8f0fe56f39/ZapretManager_LuCI.sh"
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "$ZM_URL" -o "$ZM_DIR/ZapretManager_LuCI.sh"
grep -q '^# Version: 5.100$' "$ZM_DIR/ZapretManager_LuCI.sh"
sh -n "$ZM_DIR/ZapretManager_LuCI.sh"
sh -n files/etc/init.d/zm-firstboot
sh -n files/etc/uci-defaults/10-default-lan-ip
sh -n files/etc/uci-defaults/31-luci-defaults-ru
sh -n files/etc/uci-defaults/99-zm-firstboot
sh -n files/etc/uci-defaults/60-enable-adguard-doh
sh -n files/etc/uci-defaults/70-enable-qosmate
test -s files/etc/uci-defaults/10-default-lan-ip
test -s files/etc/config/https-dns-proxy
test -s files/etc/config/qosmate
test -s files/etc/config/uhttpd
gzip -9 "$ZM_DIR/ZapretManager_LuCI.sh"

# Ensure first-boot scripts and init service are executable in the root overlay.
chmod 0755 \
  files/etc/init.d/zm-firstboot \
  files/etc/uci-defaults/10-default-lan-ip \
  files/etc/uci-defaults/31-luci-defaults-ru \
  files/etc/uci-defaults/99-zm-firstboot \
  files/etc/uci-defaults/60-enable-adguard-doh \
  files/etc/uci-defaults/70-enable-qosmate
