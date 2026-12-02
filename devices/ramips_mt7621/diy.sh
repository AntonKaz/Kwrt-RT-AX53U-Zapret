#!/bin/bash

shopt -s extglob

SHELL_FOLDER=$(dirname $(readlink -f "$0"))

# ASUSWRT-inspired AeroWRT LuCI theme (pinned upstream revision).
THEME_TMP="$(mktemp -d)"
git clone --depth 1 https://github.com/stevenke1981/openwrt-asus-theme.git "$THEME_TMP/aerowrt"
git -C "$THEME_TMP/aerowrt" checkout 315b674ef1f7757f79d0f20ca756cf7774cb0041
rm -rf package/luci-theme-aerowrt
mkdir -p package/luci-theme-aerowrt
cp -a "$THEME_TMP/aerowrt/." package/luci-theme-aerowrt/
rm -rf "$THEME_TMP"

# Embed the complete Zapret Manager installer in the read-only firmware image.
# The first-boot service installs it in persistent light mode (UI in RAM,
# compressed UI archive on flash), so no manual SSH installation is needed.
ZM_DIR="files/usr/share/zapret-manager"
mkdir -p "$ZM_DIR"
ZM_URL="https://raw.githubusercontent.com/StressOzz/Zapret-Manager/0d6d7306cd8f5609dbef3ab6d3163a8f0fe56f39/ZapretManager_LuCI.sh"
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "$ZM_URL" -o "$ZM_DIR/ZapretManager_LuCI.sh"
grep -q '^# Version: 5.100$' "$ZM_DIR/ZapretManager_LuCI.sh"
sh -n "$ZM_DIR/ZapretManager_LuCI.sh"
gzip -9 "$ZM_DIR/ZapretManager_LuCI.sh"

# Do not install the older luci-app-zapret panel alongside Zapret Manager.
# Zapret itself is installed and configured from the Manager to avoid
# maintaining two independent installers for the same service.
