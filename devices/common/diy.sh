#!/bin/bash
set -euo pipefail

# Use only ImmortalWrt's maintained feeds; no legacy Kwrt/Kiddin9 package feed.
sed -i '/^src-git telephony /d' feeds.conf.default
./scripts/feeds update -a
for feed in packages luci routing; do
  ./scripts/feeds install -a -p "$feed"
done

# Pin Argon to a release compatible with ImmortalWrt 25.12.
git clone --depth 1 --branch v3.1.1 https://github.com/jerrykuku/luci-theme-argon.git package/luci-theme-argon
test -s package/luci-theme-argon/Makefile
test -s package/luci-theme-argon/po/ru/argon-config.po
