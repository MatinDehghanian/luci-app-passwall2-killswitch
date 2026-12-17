# SPDX-License-Identifier: GPL-2.0-or-later
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-passwall2-killswitch
PKG_VERSION:=0.1.0
PKG_RELEASE:=3
PKG_LICENSE:=GPL-2.0-or-later
PKG_LICENSE_FILES:=LICENSE
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-passwall2-killswitch
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Independent PassWall2 Kill Switch
  DEPENDS:=+luci-base +firewall4 +nftables +luci-app-passwall2 +geoview +v2ray-geoip +lua +libuci-lua +luci-lib-jsonc
endef

define Package/luci-app-passwall2-killswitch/description
  Dual-stack nftables egress guard with Strict and Smart Iran GeoIP modes.
  Review candidate; disabled by default.
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	$(CP) ./LICENSE $(PKG_BUILD_DIR)/
endef

define Build/Compile
endef

define Package/luci-app-passwall2-killswitch/conffiles
/etc/config/passwall2_killswitch
endef

define Package/luci-app-passwall2-killswitch/install
	$(INSTALL_DIR) $(1)
	$(CP) ./root/. $(1)/
	chmod 0600 $(1)/etc/config/passwall2_killswitch
	$(INSTALL_DIR) $(1)/usr/share/licenses/luci-app-passwall2-killswitch
	$(INSTALL_DATA) ./LICENSE $(1)/usr/share/licenses/luci-app-passwall2-killswitch/LICENSE
	$(INSTALL_BIN) ./root/etc/init.d/passwall2-killswitch $(1)/etc/init.d/passwall2-killswitch
	$(INSTALL_BIN) ./root/usr/libexec/passwall2-killswitch/render $(1)/usr/libexec/passwall2-killswitch/render
	$(INSTALL_BIN) ./root/usr/libexec/passwall2-killswitch/ctl $(1)/usr/libexec/passwall2-killswitch/ctl
	$(INSTALL_BIN) ./root/usr/libexec/passwall2-killswitch/rules $(1)/usr/libexec/passwall2-killswitch/rules
	$(INSTALL_BIN) ./root/usr/libexec/passwall2-killswitch/status $(1)/usr/libexec/passwall2-killswitch/status
endef

define Package/luci-app-passwall2-killswitch/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /usr/libexec/passwall2-killswitch/ctl remove
endef

$(eval $(call BuildPackage,luci-app-passwall2-killswitch))
