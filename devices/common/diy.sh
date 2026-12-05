#!/bin/bash
set -euo pipefail

# Add only the optional utilities explicitly selected for this router.
sed -i '/telephony/d' feeds.conf.default
grep -q 'src-git kiddin9 ' feeds.conf.default || \
  echo 'src-git kiddin9 https://github.com/kiddin9/op-packages.git;main' >> feeds.conf.default

./scripts/feeds update -a
for feed in packages luci routing video; do
  ./scripts/feeds install -a -p "$feed"
done

./scripts/feeds install -p kiddin9 \
  luci-app-advancedplus \
  luci-app-sysctl \
  luci-app-syscontrol \
  luci-app-wizard \
  luci-app-fan \
  luci-app-footstrap-files \
  luci-app-wifihistory \
  luci-app-crontab-wizard

# Pin Argon to a release with OpenWrt/ImmortalWrt 25.12 support.
if [ ! -d package/luci-theme-argon ]; then
  git clone --depth 1 --branch v3.1.1 https://github.com/jerrykuku/luci-theme-argon.git package/luci-theme-argon
fi
test -s package/luci-theme-argon/Makefile
test -s package/luci-theme-argon/po/ru/argon-config.po

# Keep useful utilities; UPnP/NAT-PMP is intentionally not included.
sed -i "s/DEFAULT_PACKAGES:=/DEFAULT_PACKAGES:=luci-app-advancedplus luci-app-sysctl luci-app-firewall luci-app-package-manager luci-app-syscontrol luci-app-wizard luci-base luci-compat luci-app-crontab-wizard coremark wget-ssl curl autocore htop nano zram-swap kmod-lib-zstd kmod-tcp-bbr bash openssh-sftp-server block-mount resolveip ds-lite swconfig luci-app-fan luci-app-footstrap-files luci-app-wifihistory /" include/target.mk

# Conservative service limits; retain upstream kernel, OpenSSL, and package feeds.
sed -i 's/max_requests 3/max_requests 20/g' package/network/services/uhttpd/files/uhttpd.config
sed -i 's/option timeout 30/option timeout 120/g' package/system/rpcd/files/rpcd.config

rm -rf package/feeds/packages/jool package/feeds/routing/batman-adv
