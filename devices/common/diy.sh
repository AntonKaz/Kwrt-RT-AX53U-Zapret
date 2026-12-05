#!/bin/bash
set -euo pipefail

# Use only ImmortalWrt's maintained feeds; no legacy Kwrt/Kiddin9 package feed.
sed -i '/^src-git telephony /d' feeds.conf.default
./scripts/feeds update -a
# Install only packages used by this router. Installing every package from
# third-party feeds imports unrelated/broken Kconfig symbols (recursive deps).
./scripts/feeds install -p packages coremark htop nano zram-swap https-dns-proxy
./scripts/feeds install -p luci luci-app-https-dns-proxy luci-mod-network luci-base luci-compat luci-theme-bootstrap

# Pin Argon to a release compatible with ImmortalWrt 25.12.
git clone --depth 1 --branch v3.1.1 https://github.com/jerrykuku/luci-theme-argon.git package/luci-theme-argon
test -s package/luci-theme-argon/Makefile
test -s package/luci-theme-argon/po/ru/argon-config.po
