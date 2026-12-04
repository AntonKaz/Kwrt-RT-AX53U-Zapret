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

makefile = Path("package/luci-app-qosmate/Makefile")
source = makefile.read_text(encoding="utf-8")
source, count = re.subn(
    r"(?m)^\s*PO_LANG\s*:?=\s*[^\r\n]*$",
    "PO_LANG:=ru",
    source,
)
if count == 0:
    anchor = "include $(TOPDIR)/feeds/luci/luci.mk"
    if anchor not in source:
        raise SystemExit("QoSmate Makefile: missing LuCI include anchor")
    source = source.replace(anchor, "PO_LANG:=ru\n\n" + anchor, 1)
if len(re.findall(r"(?m)^PO_LANG:=ru$", source)) != 1:
    raise SystemExit("QoSmate Makefile: expected exactly one PO_LANG:=ru")
makefile.write_text(source, encoding="utf-8")
print("QoSmate Russian catalog selector verified")
PY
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

# Bridge the legacy ASUS theme to the current LuCI Ucode menu tree.
# The upstream theme uses disp.node()/node_childs(), which were removed
# from the current dispatcher API.
cat > package/luci-theme-asus/luasrc/asus_menu.lua <<'LUA'
local M = {}

local function convert(src, name)
    if type(src) ~= "table" then
        return nil
    end

    local dst = {}

    for k, v in pairs(src) do
        if k ~= "children" then
            dst[k] = v
        end
    end

    if type(dst.title) ~= "string" or dst.title == "" then
        dst.title = type(name) == "string" and name or "LuCI"
    end

    dst.nodes = {}

    local children = type(src.children) == "table" and src.children or {}
    for child_name, child in pairs(children) do
        if type(child) == "table" and child.satisfied ~= false then
            local converted = convert(child, child_name)
            if converted then
                dst.nodes[child_name] = converted
            end
        end
    end

    dst.leaf = next(dst.nodes) == nil
    return dst
end

function M.tree(disp)
    assert(type(disp.menu_json) == "function",
        "ASUS theme: current LuCI menu_json API is unavailable")

    local context = disp.context or {}
    return convert(disp.menu_json(context.authacl), "root")
end

function M.childs(node)
    local nodes = node and node.nodes or {}
    local names = {}

    for name in pairs(nodes) do
        names[#names + 1] = name
    end

    table.sort(names, function(a, b)
        local oa = tonumber(nodes[a].order) or 100
        local ob = tonumber(nodes[b].order) or 100

        if oa == ob then
            return a < b
        end

        return oa < ob
    end)

    return names
end

return M
LUA

python3 - <<'PY'
from pathlib import Path
import re

header_path = Path("package/luci-theme-asus/luasrc/view/themes/asus/header.htm")
footer_path = Path("package/luci-theme-asus/luasrc/view/themes/asus/footer.htm")

header = header_path.read_text(encoding="utf-8")
old_header = (
    "\tlocal category = request[1]\n"
    "\tlocal cattree  = category and disp.node(category)\n\n"
    "\tlocal leaf = request2[#request2]\n\n"
    "\tlocal tree = disp.node()\n"
    "\tlocal node = disp.context.dispatched\n\n"
    "\tlocal categories = disp.node_childs(tree)"
)
new_header = (
    "\tlocal category = request[1]\n"
    "\tlocal asusmenu = require \"luci.asus_menu\"\n"
    "\tlocal tree = asusmenu.tree(disp)\n"
    "\tlocal cattree = category and tree.nodes[category]\n\n"
    "\tlocal leaf = request2[#request2]\n"
    "\tlocal node = disp.context.dispatched\n\n"
    "\tlocal categories = asusmenu.childs(tree)"
)
if header.count(old_header) != 1:
    raise SystemExit("ASUS header: expected legacy menu block was not found exactly once")
header = header.replace(old_header, new_header, 1)

legacy_child_calls = header.count("disp.node_childs(")
if legacy_child_calls != 4:
    raise SystemExit(f"ASUS header: expected 4 remaining node_childs calls, found {legacy_child_calls}")
header = header.replace("disp.node_childs(", "asusmenu.childs(")

if header.count("tree.nodes[category].ucidata") != 1:
    raise SystemExit("ASUS header: expected obsolete ucidata condition was not found exactly once")
header = header.replace("tree.nodes[category].ucidata", "tree.nodes[category]", 1)

if header.count("http.build_querystring(k.query)") != 1:
    raise SystemExit("ASUS header: expected legacy k.query typo was not found exactly once")
header = header.replace("http.build_querystring(k.query)", "http.build_querystring(nnode.query)", 1)

if "disp.node(" in header or "disp.node_childs(" in header:
    raise SystemExit("ASUS header: legacy dispatcher menu API remains")
header_path.write_text(header, encoding="utf-8")

footer = footer_path.read_text(encoding="utf-8")
old_footer = (
    "\tlocal tree = disp.node()\n"
    "\tlocal categories = disp.node_childs(tree)"
)
new_footer = (
    "\tlocal asusmenu = require \"luci.asus_menu\"\n"
    "\tlocal tree = asusmenu.tree(disp)\n"
    "\tlocal categories = asusmenu.childs(tree)"
)
if footer.count(old_footer) != 1:
    raise SystemExit("ASUS footer: expected legacy menu block was not found exactly once")
footer = footer.replace(old_footer, new_footer, 1)
if "disp.node(" in footer or "disp.node_childs(" in footer:
    raise SystemExit("ASUS footer: legacy dispatcher menu API remains")
footer_path.write_text(footer, encoding="utf-8")

# The Kiddin9 my-default-settings package redirects Wi-Fi-equipped routers
# to a dashboard route that does not exist in the current LuCI status menu.
wizard_path = Path(
    "package/feeds/kiddin9/my-default-settings/files/usr/lib/lua/luci/controller/wizard.lua"
)
if not wizard_path.is_file():
    raise SystemExit(f"Wizard controller not found at expected feed path: {wizard_path}")
wizard = wizard_path.read_text(encoding="utf-8")
dashboard_pattern = re.compile(
    r'target\s*=\s*\{\s*"admin"\s*,\s*"status"\s*,\s*"dashboard"\s*\}'
)
wizard, count = dashboard_pattern.subn(
    'target = {"admin", "status", "overview"}',
    wizard
)
if count != 2:
    raise SystemExit(f"Wizard controller: expected 2 dashboard redirects, patched {count}")
wizard_path.write_text(wizard, encoding="utf-8")

# Fail early if the compatibility layer or route correction is incomplete.
assert "asusmenu.tree(disp)" in header
assert "asusmenu.childs(" in header
assert "type(dst.title) ~= \"string\"" in Path(
    "package/luci-theme-asus/luasrc/asus_menu.lua"
).read_text(encoding="utf-8")
assert '"status", "dashboard"' not in wizard
print("ASUS LuCI compatibility patch verified")
print("Wizard dashboard redirects corrected: 2")
PY

# Embed the full Zapret Manager installer from a pinned upstream revision.
# First boot installs it in persistent light mode: UI pages in RAM, compressed
# UI archive and backend on flash. No manual SSH installation is required.
ZM_DIR="files/usr/share/zapret-manager"
mkdir -p "$ZM_DIR"
ZM_URL="https://raw.githubusercontent.com/StressOzz/Zapret-Manager/0d6d7306cd8f5609dbef3ab6d3163a8f0fe56f39/ZapretManager_LuCI.sh"
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "$ZM_URL" -o "$ZM_DIR/ZapretManager_LuCI.sh"
# Use the UPX-packed static MIPSel Rust proxy binary to reduce overlay-flash use.
python3 - <<'PY'
from pathlib import Path
p = Path("files/usr/share/zapret-manager/ZapretManager_LuCI.sh")
s = p.read_text(encoding="utf-8")
old = 'mipsel*) echo "tg-ws-proxy-mipsel-unknown-linux-musl" ;;'
new = 'mipsel*) echo "tg-ws-proxy-mipsel-unknown-linux-musl-upx" ;;'
if s.count(old) != 1:
    raise SystemExit("Zapret Manager: expected one MIPSel Rust asset selector")
s = s.replace(old, new, 1)
if s.count(new) != 1:
    raise SystemExit("Zapret Manager: UPX MIPSel asset selector verification failed")
p.write_text(s, encoding="utf-8")
print("TG WS Proxy: UPX-packed MIPSel binary selected")
PY
grep -q '^# Version: 5.100$' "$ZM_DIR/ZapretManager_LuCI.sh"
sh -n "$ZM_DIR/ZapretManager_LuCI.sh"
sh -n files/etc/init.d/zm-firstboot
sh -n files/usr/sbin/zm-firstboot-run
sh -n files/usr/sbin/zm-autoconfig
test -s files/usr/sbin/zm-firstboot-run
test -s files/usr/sbin/zm-autoconfig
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
  files/usr/sbin/zm-firstboot-run \
  files/usr/sbin/zm-autoconfig \
  files/etc/uci-defaults/10-default-lan-ip \
  files/etc/uci-defaults/31-luci-defaults-ru \
  files/etc/uci-defaults/99-zm-firstboot \
  files/etc/uci-defaults/60-enable-adguard-doh \
  files/etc/uci-defaults/70-enable-qosmate


# Bundle all Telegram proxy payloads in SquashFS; do not install large binaries into overlay.
TG_ROOT="files"
TG_TMP="$(mktemp -d)"
mkdir -p "$TG_ROOT/usr/bin" "$TG_ROOT/usr/sbin" "$TG_ROOT/etc/init.d" "$TG_ROOT/etc/config" "$TG_ROOT/etc/tg-ws-proxy"
extract_ipk_data() {
  local ipk="$1" member
  if member="$(ar t "$ipk" 2>/dev/null | grep -E '^data\.tar\.(gz|xz)
# Go MTProto
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/spatiumstas/tg-ws-proxy-go/releases/download/0.11-rev3/tg-ws-proxy_0.11-3_openwrt_mipsel_24kc.ipk" -o "$TG_TMP/mtproto.ipk"
extract_ipk_data "$TG_TMP/mtproto.ipk"
test -x "$TG_ROOT/usr/bin/tg-ws-proxy"
test -x "$TG_ROOT/etc/init.d/tg-ws-proxy"
# Go SOCKS5
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/d0mhate/-tg-ws-proxy-Manager-go/releases/download/v1.4.1/tg-ws-proxy-openwrt-mipsel_24kc" -o "$TG_ROOT/usr/bin/tg-ws-proxy-go"
chmod 0755 "$TG_ROOT/usr/bin/tg-ws-proxy-go"
cat > "$TG_ROOT/etc/init.d/tg-ws-proxy-go" <<'INIT'
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/tg-ws-proxy-go --host 0.0.0.0 --port 2080 --cf-proxy --cf-proxy-first --cf-balance
    procd_set_param respawn
    procd_close_instance
}
INIT
chmod 0755 "$TG_ROOT/etc/init.d/tg-ws-proxy-go"
echo "1.4.1" > "$TG_ROOT/etc/tg-ws-proxy-go.ver"
# Rust MTProto + Rust SOCKS5 mode
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/valnesfjord/tg-ws-proxy-rs/releases/download/v2.7.3/tg-ws-proxy-mipsel-unknown-linux-musl-upx.tar.gz" -o "$TG_TMP/rust.tar.gz"
mkdir -p "$TG_TMP/rust"
tar -xzf "$TG_TMP/rust.tar.gz" -C "$TG_TMP/rust"
RUST_BIN="$(find "$TG_TMP/rust" -type f -name 'tg-ws-proxy*' -print -quit)"
test -n "$RUST_BIN"
install -m 0755 "$RUST_BIN" "$TG_ROOT/usr/bin/tg-ws-proxy-rs"
echo "2.7.3" > "$TG_ROOT/etc/tg-ws-proxy-rs.ver"
# sTGWS
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://gitlab.com/xyzmean/brb/-/raw/main/dist/tgws-0.3.1-1_mipsel_24kc.ipk" -o "$TG_TMP/tgws.ipk"
extract_ipk_data "$TG_TMP/tgws.ipk"
test -x "$TG_ROOT/etc/init.d/tgws"
test -x "$TG_ROOT/usr/sbin/tgws"
test -x "$TG_ROOT/usr/sbin/stgws"
cat > "$TG_ROOT/etc/config/tg-ws-proxy" <<'UCI'
config tg-ws-proxy 'main'
        option enabled '1'
        option user 'root'
UCI
cat > "$TG_ROOT/etc/tg-ws-proxy/config.conf" <<'CONF'
HOST=0.0.0.0
PORT=1443
DC_IP_DEFAULT=149.154.167.220
DC_IP_DEFAULT_POOL=""
FAKE_TLS_DOMAIN=""
CFPROXY_DOMAINS=""
CFPROXY_DOMAINS_URL="https://raw.githubusercontent.com/Flowseal/tg-ws-proxy/main/.github/cfproxy-domains.txt"
CFPROXY_WORKER_DOMAINS=""
EXTRA_ARGS=""
CONF
: > "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
chmod 0600 "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
UPX_BIN="$(command -v upx || command -v upx-ucl || true)"
if [ -n "$UPX_BIN" ]; then
  for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go"; do
    [ -s "$f" ] || continue
    cp -p "$f" "$f.pre-upx"
    if "$UPX_BIN" --best --lzma "$f" >/dev/null 2>&1 && "$UPX_BIN" -t "$f" >/dev/null 2>&1; then
      rm -f "$f.pre-upx"
    else
      mv -f "$f.pre-upx" "$f"
    fi
  done
fi
for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go" "$TG_ROOT/usr/bin/tg-ws-proxy-rs" "$TG_ROOT/etc/init.d/tg-ws-proxy" "$TG_ROOT/etc/init.d/tg-ws-proxy-go" "$TG_ROOT/etc/init.d/tgws" "$TG_ROOT/usr/sbin/tgws" "$TG_ROOT/usr/sbin/stgws"; do
  test -x "$f" || { echo "::error::Telegram component missing or not executable: $f"; exit 1; }
done
rm -rf "$TG_TMP"
chmod 0755 "$TG_ROOT/etc/uci-defaults/20-disable-flow-offloading"
echo "Embedded Telegram components: Go MTProto, Go SOCKS5, Rust MTProto, Rust SOCKS5 mode, sTGWS"
 | head -n1)" && [ -n "$member" ]; then
    case "$member" in
      data.tar.gz) ar p "$ipk" "$member" | tar -xz -C "$TG_ROOT" --no-same-owner ;;
      data.tar.xz) ar p "$ipk" "$member" | tar -xJ -C "$TG_ROOT" --no-same-owner ;;
    esac
  else
    # sTGWS is published as a legacy IPK (outer tar.gz containing data.tar.gz).
    member="$(tar -tzf "$ipk" | grep -E '(^|/)data\.tar\.(gz|xz)
# Go MTProto
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/spatiumstas/tg-ws-proxy-go/releases/download/0.11-rev3/tg-ws-proxy_0.11-3_openwrt_mipsel_24kc.ipk" -o "$TG_TMP/mtproto.ipk"
extract_ipk_data "$TG_TMP/mtproto.ipk"
test -x "$TG_ROOT/usr/bin/tg-ws-proxy"
test -x "$TG_ROOT/etc/init.d/tg-ws-proxy"
# Go SOCKS5
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/d0mhate/-tg-ws-proxy-Manager-go/releases/download/v1.4.1/tg-ws-proxy-openwrt-mipsel_24kc" -o "$TG_ROOT/usr/bin/tg-ws-proxy-go"
chmod 0755 "$TG_ROOT/usr/bin/tg-ws-proxy-go"
cat > "$TG_ROOT/etc/init.d/tg-ws-proxy-go" <<'INIT'
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/tg-ws-proxy-go --host 0.0.0.0 --port 2080 --cf-proxy --cf-proxy-first --cf-balance
    procd_set_param respawn
    procd_close_instance
}
INIT
chmod 0755 "$TG_ROOT/etc/init.d/tg-ws-proxy-go"
echo "1.4.1" > "$TG_ROOT/etc/tg-ws-proxy-go.ver"
# Rust MTProto + Rust SOCKS5 mode
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/valnesfjord/tg-ws-proxy-rs/releases/download/v2.7.3/tg-ws-proxy-mipsel-unknown-linux-musl-upx.tar.gz" -o "$TG_TMP/rust.tar.gz"
mkdir -p "$TG_TMP/rust"
tar -xzf "$TG_TMP/rust.tar.gz" -C "$TG_TMP/rust"
RUST_BIN="$(find "$TG_TMP/rust" -type f -name 'tg-ws-proxy*' -print -quit)"
test -n "$RUST_BIN"
install -m 0755 "$RUST_BIN" "$TG_ROOT/usr/bin/tg-ws-proxy-rs"
echo "2.7.3" > "$TG_ROOT/etc/tg-ws-proxy-rs.ver"
# sTGWS
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://gitlab.com/xyzmean/brb/-/raw/main/dist/tgws-0.3.1-1_mipsel_24kc.ipk" -o "$TG_TMP/tgws.ipk"
extract_ipk_data "$TG_TMP/tgws.ipk"
test -x "$TG_ROOT/etc/init.d/tgws"
test -x "$TG_ROOT/usr/sbin/tgws"
test -x "$TG_ROOT/usr/sbin/stgws"
cat > "$TG_ROOT/etc/config/tg-ws-proxy" <<'UCI'
config tg-ws-proxy 'main'
        option enabled '1'
        option user 'root'
UCI
cat > "$TG_ROOT/etc/tg-ws-proxy/config.conf" <<'CONF'
HOST=0.0.0.0
PORT=1443
DC_IP_DEFAULT=149.154.167.220
DC_IP_DEFAULT_POOL=""
FAKE_TLS_DOMAIN=""
CFPROXY_DOMAINS=""
CFPROXY_DOMAINS_URL="https://raw.githubusercontent.com/Flowseal/tg-ws-proxy/main/.github/cfproxy-domains.txt"
CFPROXY_WORKER_DOMAINS=""
EXTRA_ARGS=""
CONF
: > "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
chmod 0600 "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
UPX_BIN="$(command -v upx || command -v upx-ucl || true)"
if [ -n "$UPX_BIN" ]; then
  for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go"; do
    [ -s "$f" ] || continue
    cp -p "$f" "$f.pre-upx"
    if "$UPX_BIN" --best --lzma "$f" >/dev/null 2>&1 && "$UPX_BIN" -t "$f" >/dev/null 2>&1; then
      rm -f "$f.pre-upx"
    else
      mv -f "$f.pre-upx" "$f"
    fi
  done
fi
for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go" "$TG_ROOT/usr/bin/tg-ws-proxy-rs" "$TG_ROOT/etc/init.d/tg-ws-proxy" "$TG_ROOT/etc/init.d/tg-ws-proxy-go" "$TG_ROOT/etc/init.d/tgws" "$TG_ROOT/usr/sbin/tgws" "$TG_ROOT/usr/sbin/stgws"; do
  test -x "$f" || { echo "::error::Telegram component missing or not executable: $f"; exit 1; }
done
rm -rf "$TG_TMP"
chmod 0755 "$TG_ROOT/etc/uci-defaults/20-disable-flow-offloading"
echo "Embedded Telegram components: Go MTProto, Go SOCKS5, Rust MTProto, Rust SOCKS5 mode, sTGWS"
 | head -n1)"
    [ -n "$member" ] || { echo "::error::No embedded data archive in $ipk"; return 1; }
    case "$member" in
      *.gz) tar -xOf "$ipk" "$member" | tar -xz -C "$TG_ROOT" --no-same-owner ;;
      *.xz) tar -xOf "$ipk" "$member" | tar -xJ -C "$TG_ROOT" --no-same-owner ;;
    esac
  fi
}
# Go MTProto
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/spatiumstas/tg-ws-proxy-go/releases/download/0.11-rev3/tg-ws-proxy_0.11-3_openwrt_mipsel_24kc.ipk" -o "$TG_TMP/mtproto.ipk"
extract_ipk_data "$TG_TMP/mtproto.ipk"
test -x "$TG_ROOT/usr/bin/tg-ws-proxy"
test -x "$TG_ROOT/etc/init.d/tg-ws-proxy"
# Go SOCKS5
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/d0mhate/-tg-ws-proxy-Manager-go/releases/download/v1.4.1/tg-ws-proxy-openwrt-mipsel_24kc" -o "$TG_ROOT/usr/bin/tg-ws-proxy-go"
chmod 0755 "$TG_ROOT/usr/bin/tg-ws-proxy-go"
cat > "$TG_ROOT/etc/init.d/tg-ws-proxy-go" <<'INIT'
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/tg-ws-proxy-go --host 0.0.0.0 --port 2080 --cf-proxy --cf-proxy-first --cf-balance
    procd_set_param respawn
    procd_close_instance
}
INIT
chmod 0755 "$TG_ROOT/etc/init.d/tg-ws-proxy-go"
echo "1.4.1" > "$TG_ROOT/etc/tg-ws-proxy-go.ver"
# Rust MTProto + Rust SOCKS5 mode
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://github.com/valnesfjord/tg-ws-proxy-rs/releases/download/v2.7.3/tg-ws-proxy-mipsel-unknown-linux-musl-upx.tar.gz" -o "$TG_TMP/rust.tar.gz"
mkdir -p "$TG_TMP/rust"
tar -xzf "$TG_TMP/rust.tar.gz" -C "$TG_TMP/rust"
RUST_BIN="$(find "$TG_TMP/rust" -type f -name 'tg-ws-proxy*' -print -quit)"
test -n "$RUST_BIN"
install -m 0755 "$RUST_BIN" "$TG_ROOT/usr/bin/tg-ws-proxy-rs"
echo "2.7.3" > "$TG_ROOT/etc/tg-ws-proxy-rs.ver"
# sTGWS
curl -fL --retry 3 --connect-timeout 15 --max-time 240 "https://gitlab.com/xyzmean/brb/-/raw/main/dist/tgws-0.3.1-1_mipsel_24kc.ipk" -o "$TG_TMP/tgws.ipk"
extract_ipk_data "$TG_TMP/tgws.ipk"
test -x "$TG_ROOT/etc/init.d/tgws"
test -x "$TG_ROOT/usr/sbin/tgws"
test -x "$TG_ROOT/usr/sbin/stgws"
cat > "$TG_ROOT/etc/config/tg-ws-proxy" <<'UCI'
config tg-ws-proxy 'main'
        option enabled '1'
        option user 'root'
UCI
cat > "$TG_ROOT/etc/tg-ws-proxy/config.conf" <<'CONF'
HOST=0.0.0.0
PORT=1443
DC_IP_DEFAULT=149.154.167.220
DC_IP_DEFAULT_POOL=""
FAKE_TLS_DOMAIN=""
CFPROXY_DOMAINS=""
CFPROXY_DOMAINS_URL="https://raw.githubusercontent.com/Flowseal/tg-ws-proxy/main/.github/cfproxy-domains.txt"
CFPROXY_WORKER_DOMAINS=""
EXTRA_ARGS=""
CONF
: > "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
chmod 0600 "$TG_ROOT/etc/tg-ws-proxy/secret.conf"
UPX_BIN="$(command -v upx || command -v upx-ucl || true)"
if [ -n "$UPX_BIN" ]; then
  for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go"; do
    [ -s "$f" ] || continue
    cp -p "$f" "$f.pre-upx"
    if "$UPX_BIN" --best --lzma "$f" >/dev/null 2>&1 && "$UPX_BIN" -t "$f" >/dev/null 2>&1; then
      rm -f "$f.pre-upx"
    else
      mv -f "$f.pre-upx" "$f"
    fi
  done
fi
for f in "$TG_ROOT/usr/bin/tg-ws-proxy" "$TG_ROOT/usr/bin/tg-ws-proxy-go" "$TG_ROOT/usr/bin/tg-ws-proxy-rs" "$TG_ROOT/etc/init.d/tg-ws-proxy" "$TG_ROOT/etc/init.d/tg-ws-proxy-go" "$TG_ROOT/etc/init.d/tgws" "$TG_ROOT/usr/sbin/tgws" "$TG_ROOT/usr/sbin/stgws"; do
  test -x "$f" || { echo "::error::Telegram component missing or not executable: $f"; exit 1; }
done
rm -rf "$TG_TMP"
chmod 0755 "$TG_ROOT/etc/uci-defaults/20-disable-flow-offloading"
echo "Embedded Telegram components: Go MTProto, Go SOCKS5, Rust MTProto, Rust SOCKS5 mode, sTGWS"
