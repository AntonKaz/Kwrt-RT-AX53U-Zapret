#!/bin/bash
set -Eeuo pipefail
trap 'rc=$?; echo "::error::RT-AX53U custom configuration failed at line ${LINENO} (exit ${rc})"; exit "$rc"' ERR
set -x

shopt -s extglob

SHELL_FOLDER=$(dirname "$(readlink -f "$0")")

# Build the ordinary Zapret engine for this target; the full Manager UI
# is installed separately on first boot and manages this engine.
grep -q '^src-git zapret ' feeds.conf.default || echo 'src-git zapret https://github.com/remittor/zapret-openwrt.git;zap1' >> feeds.conf.default
./scripts/feeds update zapret
./scripts/feeds install -p zapret zapret


# Build QoSmate backend and a packaged LuCI frontend with Russian translations.
# Pin upstream sources so builds are reproducible.
QOSMATE_BACKEND="c5078438f8dbac8098f9d08125d4bfdc789d1ac2"
QOSMATE_FRONTEND="11c6e64f81b1ea83ed1ce45b253535e67f9a30e5"
git clone https://github.com/hudra0/qosmate.git package/qosmate
git -C package/qosmate checkout --detach "$QOSMATE_BACKEND"
git clone https://github.com/hudra0/luci-app-qosmate.git package/luci-app-qosmate
git -C package/luci-app-qosmate checkout --detach "$QOSMATE_FRONTEND"
python3 - <<'PY'
from pathlib import Path
import re
p = Path("package/luci-app-qosmate/Makefile")
s = p.read_text(encoding="utf-8")
# Replace the upstream language selector independent of whitespace or its old value.
s, count = re.subn(r"(?m)^\\s*PO_LANG\\s*:?=\\s*[^\\r\\n]*$", "PO_LANG:=ru", s)
if count == 0:
    anchor = "include $(TOPDIR)/feeds/luci/luci.mk"
    if anchor not in s:
        raise SystemExit("QoSmate Makefile has no LuCI include anchor; cannot set Russian catalog safely")
    s = s.replace(anchor, "PO_LANG:=ru\\n\\n" + anchor, 1)
if len(re.findall(r"(?m)^PO_LANG:=ru$", s)) != 1:
    raise SystemExit("Failed to enforce exactly one PO_LANG:=ru declaration")
p.write_text(s, encoding="utf-8")
print("QoSmate translation language fixed: PO_LANG:=ru")
PY
grep -q '^PO_LANG:=ru
# Ensure translation and profile destinations exist before copying.
mkdir -p package/luci-app-qosmate/po/ru package/luci-app-qosmate/htdocs/luci-static/resources/view
cp "$SHELL_FOLDER/qosmate-ru.po" package/luci-app-qosmate/po/ru/qosmate.po
cp "$SHELL_FOLDER/qosmate-profiles.js" package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js
# Upstream omits the statistics RPC helper from its install recipe; add it deterministically.
python3 - <<'PY'
from pathlib import Path
p = Path("package/luci-app-qosmate/Makefile")
s = p.read_text(encoding="utf-8")
stats = "\t$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.qosmate_stats $(1)/usr/libexec/rpcd/"
if "luci.qosmate_stats" not in s:
    anchor = "\t$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.qosmate $(1)/usr/libexec/rpcd/"
    if anchor not in s:
        raise SystemExit("Cannot find QoSmate RPC install line in frontend Makefile")
    s = s.replace(anchor, anchor + "\n" + stats, 1)
p.write_text(s, encoding="utf-8")
PY
python3 - <<'PY'
import json
p = "package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json"
with open(p, encoding="utf-8") as f:
    menu = json.load(f)
titles = {
    "admin/network/qosmate": "Управление трафиком (QoSmate)",
    "admin/network/qosmate/settings": "Основные настройки",
    "admin/network/qosmate/hfsc": "Игровой приоритет (HFSC)",
    "admin/network/qosmate/cake": "CAKE",
    "admin/network/qosmate/advanced": "Дополнительно",
    "admin/network/qosmate/rules": "Правила трафика",
    "admin/network/qosmate/ipsets": "IP-наборы",
    "admin/network/qosmate/ratelimits": "Ограничения скорости",
    "admin/network/qosmate/custom_rules": "Пользовательские правила",
    "admin/network/qosmate/connections": "Соединения",
    "admin/network/qosmate/statistics": "Статистика"
}
for key, title in titles.items():
    if key in menu:
        menu[key]["title"] = title
menu["admin/network/qosmate/profiles"] = {
    "title": "Профили",
    "order": 5,
    "action": {"type": "view", "path": "qosmate/profiles"},
    "depends": {"acl": ["luci-app-qosmate"], "uci": {"qosmate": True}}
}
with open(p, "w", encoding="utf-8") as f:
    json.dump(menu, f, ensure_ascii=False, indent=4)
    f.write("\n")
PY
# Fail with an explicit path instead of a silent test(1) exit.
for required in \
  package/qosmate/Makefile \
  package/luci-app-qosmate/Makefile \
  package/luci-app-qosmate/po/ru/qosmate.po \
  package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js \
  package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json \
  package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate \
  package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate_stats \
  package/luci-app-qosmate/root/usr/share/rpcd/acl.d/luci-app-qosmate.json; do
  test -s "$required" || { echo "::error::Required QoSmate file missing or empty: $required"; exit 1; }
done
test -s package/luci-app-qosmate/po/ru/qosmate.po
test -s package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js
test -s package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json
grep -q '"path": "qosmate/profiles"' package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json
test -s package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate
test -s package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate_stats
grep -q 'luci.qosmate_stats' package/luci-app-qosmate/Makefile
test -s package/luci-app-qosmate/root/usr/share/rpcd/acl.d/luci-app-qosmate.json


# Build the selected ASUS Original-style LuCI theme from a pinned upstream revision.
THEME_TMP="$(mktemp -d)"
git init "$THEME_TMP/asus"
git -C "$THEME_TMP/asus" remote add origin https://github.com/FUjr/luci-theme-asus.git
git -C "$THEME_TMP/asus" fetch --depth 1 origin 6d619ab4fbbd5dc62e7553abe9a9cf82000efb1c
git -C "$THEME_TMP/asus" checkout --detach FETCH_HEAD
rm -rf package/luci-theme-asus
mkdir -p package/luci-theme-asus
cp -a "$THEME_TMP/asus/." package/luci-theme-asus/
rm -rf package/luci-theme-asus/.git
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
gzip -9 "$ZM_DIR/ZapretManager_LuCI.sh"

# Ensure first-boot scripts and init service are executable in the root overlay.
chmod 0755 \
  files/etc/init.d/zm-firstboot \
  files/etc/uci-defaults/10-default-lan-ip \
  files/etc/uci-defaults/31-luci-defaults-ru \
  files/etc/uci-defaults/99-zm-firstboot \
  files/etc/uci-defaults/60-enable-adguard-doh \
  files/etc/uci-defaults/70-enable-qosmate
 package/luci-app-qosmate/Makefile
# Ensure translation and profile destinations exist before copying.
mkdir -p package/luci-app-qosmate/po/ru package/luci-app-qosmate/htdocs/luci-static/resources/view
cp "$SHELL_FOLDER/qosmate-ru.po" package/luci-app-qosmate/po/ru/qosmate.po
cp "$SHELL_FOLDER/qosmate-profiles.js" package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js
# Upstream omits the statistics RPC helper from its install recipe; add it deterministically.
python3 - <<'PY'
from pathlib import Path
p = Path("package/luci-app-qosmate/Makefile")
s = p.read_text(encoding="utf-8")
stats = "\t$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.qosmate_stats $(1)/usr/libexec/rpcd/"
if "luci.qosmate_stats" not in s:
    anchor = "\t$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.qosmate $(1)/usr/libexec/rpcd/"
    if anchor not in s:
        raise SystemExit("Cannot find QoSmate RPC install line in frontend Makefile")
    s = s.replace(anchor, anchor + "\n" + stats, 1)
p.write_text(s, encoding="utf-8")
PY
python3 - <<'PY'
import json
p = "package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json"
with open(p, encoding="utf-8") as f:
    menu = json.load(f)
titles = {
    "admin/network/qosmate": "Управление трафиком (QoSmate)",
    "admin/network/qosmate/settings": "Основные настройки",
    "admin/network/qosmate/hfsc": "Игровой приоритет (HFSC)",
    "admin/network/qosmate/cake": "CAKE",
    "admin/network/qosmate/advanced": "Дополнительно",
    "admin/network/qosmate/rules": "Правила трафика",
    "admin/network/qosmate/ipsets": "IP-наборы",
    "admin/network/qosmate/ratelimits": "Ограничения скорости",
    "admin/network/qosmate/custom_rules": "Пользовательские правила",
    "admin/network/qosmate/connections": "Соединения",
    "admin/network/qosmate/statistics": "Статистика"
}
for key, title in titles.items():
    if key in menu:
        menu[key]["title"] = title
menu["admin/network/qosmate/profiles"] = {
    "title": "Профили",
    "order": 5,
    "action": {"type": "view", "path": "qosmate/profiles"},
    "depends": {"acl": ["luci-app-qosmate"], "uci": {"qosmate": True}}
}
with open(p, "w", encoding="utf-8") as f:
    json.dump(menu, f, ensure_ascii=False, indent=4)
    f.write("\n")
PY
# Fail with an explicit path instead of a silent test(1) exit.
for required in \
  package/qosmate/Makefile \
  package/luci-app-qosmate/Makefile \
  package/luci-app-qosmate/po/ru/qosmate.po \
  package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js \
  package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json \
  package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate \
  package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate_stats \
  package/luci-app-qosmate/root/usr/share/rpcd/acl.d/luci-app-qosmate.json; do
  test -s "$required" || { echo "::error::Required QoSmate file missing or empty: $required"; exit 1; }
done
test -s package/luci-app-qosmate/po/ru/qosmate.po
test -s package/luci-app-qosmate/htdocs/luci-static/resources/view/profiles.js
test -s package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json
grep -q '"path": "qosmate/profiles"' package/luci-app-qosmate/root/usr/share/luci/menu.d/luci-app-qosmate.json
test -s package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate
test -s package/luci-app-qosmate/root/usr/libexec/rpcd/luci.qosmate_stats
grep -q 'luci.qosmate_stats' package/luci-app-qosmate/Makefile
test -s package/luci-app-qosmate/root/usr/share/rpcd/acl.d/luci-app-qosmate.json


# Build the selected ASUS Original-style LuCI theme from a pinned upstream revision.
THEME_TMP="$(mktemp -d)"
git init "$THEME_TMP/asus"
git -C "$THEME_TMP/asus" remote add origin https://github.com/FUjr/luci-theme-asus.git
git -C "$THEME_TMP/asus" fetch --depth 1 origin 6d619ab4fbbd5dc62e7553abe9a9cf82000efb1c
git -C "$THEME_TMP/asus" checkout --detach FETCH_HEAD
rm -rf package/luci-theme-asus
mkdir -p package/luci-theme-asus
cp -a "$THEME_TMP/asus/." package/luci-theme-asus/
rm -rf package/luci-theme-asus/.git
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
gzip -9 "$ZM_DIR/ZapretManager_LuCI.sh"

# Ensure first-boot scripts and init service are executable in the root overlay.
chmod 0755 \
  files/etc/init.d/zm-firstboot \
  files/etc/uci-defaults/10-default-lan-ip \
  files/etc/uci-defaults/31-luci-defaults-ru \
  files/etc/uci-defaults/99-zm-firstboot \
  files/etc/uci-defaults/60-enable-adguard-doh \
  files/etc/uci-defaults/70-enable-qosmate
