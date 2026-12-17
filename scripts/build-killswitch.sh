#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-"$ROOT/killswitch-artifacts"}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
IB=openwrt-imagebuilder-25.12.5-qualcommax-ipq807x.Linux-x86_64
BASE=https://downloads.openwrt.org/releases/25.12.5/targets/qualcommax/ipq807x
curl --retry 3 -fL "$BASE/$IB.tar.zst" -o "$WORK/imagebuilder.tar.zst"
printf '%s  %s\n' 81faa256975900d1d5f07d57c06881996802ef09f3d7ee27e74cb99136e7a6b5 "$WORK/imagebuilder.tar.zst" | sha256sum -c -
mkdir "$WORK/ib"
tar --zstd -xf "$WORK/imagebuilder.tar.zst" -C "$WORK/ib" --strip-components=1
APK="$WORK/ib/staging_dir/host/bin/apk"
PKG=luci-app-passwall2-killswitch
VERSION=0.1.0-r3
STAGE="$WORK/root"
cp -a "$ROOT/root" "$STAGE"
mkdir -p "$STAGE/usr/share/licenses/$PKG"
cp "$ROOT/LICENSE" "$STAGE/usr/share/licenses/$PKG/LICENSE"
chmod 0755 "$STAGE/etc/init.d/passwall2-killswitch" "$STAGE/usr/libexec/passwall2-killswitch/"*
chmod 0644 "$STAGE/usr/libexec/passwall2-killswitch/policy.lua"
chmod 0600 "$STAGE/etc/config/passwall2_killswitch"
mkdir -p "$STAGE/lib/apk/packages"
(
  cd "$STAGE"
  find . -type f -printf '/%P\n' | sort > "$WORK/filelist"
)
mv "$WORK/filelist" "$STAGE/lib/apk/packages/$PKG.list"
printf '/etc/config/passwall2_killswitch\n' > "$STAGE/lib/apk/packages/$PKG.conffiles"
printf '/etc/config/passwall2_killswitch %s\n' "$(sha256sum "$STAGE/etc/config/passwall2_killswitch" | cut -d' ' -f1)" > "$STAGE/lib/apk/packages/$PKG.conffiles_static"
# OpenWrt default_postinst honors IPKG_INSTROOT. Reuse it for upgrades.
sed '2i export PKG_UPGRADE=1' "$ROOT/packaging/post-install" > "$WORK/post-upgrade"
openssl ecparam -name prime256v1 -genkey -noout -out "$WORK/private.pem"
openssl ec -in "$WORK/private.pem" -pubout -out "$OUT/killswitch-public.pem"
# mkpkg stores names from the APK root's passwd and group databases.
# The ImageBuilder loader cannot reliably preload the host fakeroot library.
mkdir -p "$WORK/ids/etc"
printf 'root:x:%s:%s:root:/root:/bin/sh\n' "$(id -u)" "$(id -g)" > "$WORK/ids/etc/passwd"
printf 'root:x:%s:\n' "$(id -g)" > "$WORK/ids/etc/group"
SOURCE_DATE_EPOCH=0 "$APK" mkpkg --root "$WORK/ids" \
  --info "name:$PKG" --info "version:$VERSION" --info 'arch:noarch' \
  --info 'description:Independent PassWall2 nftables egress guard' \
  --info 'license:GPL-2.0-or-later' --info "origin:$PKG" \
  --info 'depends:luci-base firewall4 nftables luci-app-passwall2 geoview v2ray-geoip lua libuci-lua luci-lib-jsonc' \
  --script "post-install:$ROOT/packaging/post-install" \
  --script "post-upgrade:$WORK/post-upgrade" \
  --script "pre-deinstall:$ROOT/packaging/pre-deinstall" \
  --files "$STAGE" --sign "$WORK/private.pem" --output "$OUT/$PKG-$VERSION.apk"
mkdir "$WORK/keys"
cp "$OUT/killswitch-public.pem" "$WORK/keys/"
"$APK" verify --keys-dir "$WORK/keys" "$OUT/$PKG-$VERSION.apk"
"$APK" adbdump --keys-dir "$WORK/keys" "$OUT/$PKG-$VERSION.apk" > "$OUT/package.adbdump"
awk '
  $1 == "user:" || $1 == "group:" { if ($2 != "root") exit 1; owners++ }
  /^# sig / && /: OK$/ { trusted++ }
  END { if (!owners || !trusted) exit 1 }
' "$OUT/package.adbdump"
cp "$ROOT/README.md" "$ROOT/README.fa.md" "$ROOT/LICENSE" "$OUT/"
(cd "$OUT" && sha256sum *.apk killswitch-public.pem README.md README.fa.md LICENSE package.adbdump > SHA256SUMS)
