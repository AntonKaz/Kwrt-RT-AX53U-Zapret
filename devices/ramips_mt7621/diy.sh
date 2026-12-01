#!/bin/bash

shopt -s extglob

SHELL_FOLDER=$(dirname $(readlink -f "$0"))



# Zapret feed (pinned to the OpenWrt 25.12-compatible integration branch)
grep -q '^src-git zapret ' feeds.conf.default || echo 'src-git zapret https://github.com/remittor/zapret-openwrt.git;zap1' >> feeds.conf.default
./scripts/feeds update zapret
./scripts/feeds install -p zapret zapret luci-app-zapret
