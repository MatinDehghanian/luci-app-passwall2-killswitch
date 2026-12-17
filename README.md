# PassWall2 Kill Switch — review candidate 0.1.0

**Avoid the original v0.1.0-alpha.1 APK (r1).** It embeds the CI runner
as file owner. On OpenWrt 25.12.6 this produced scripts writable by
`nobody` that run as root. The r2 build sets root ownership and checks
the signed metadata. The original release assets are unchanged.

A standalone, default-disabled LuCI package for nftables-based OpenWrt.
The initial build uses a SHA256-pinned official OpenWrt 25.12.5 ImageBuilder host APK tool. The package itself is architecture-independent (noarch), but kernel/firewall and PassWall2 compatibility must be verified for each router. It does not replace or patch PassWall2.
Do not install or activate this candidate on a production router until the
workflow and a locally supervised hardware test pass.

## Modes

- **Disabled**: removes only the owned `inet pw2ks` table.
- **Smart** reads the global PassWall2 shunt's assigned rules in UCI order.
  Direct grants eligible IPv4 and IPv6 destinations. Proxy and Block deny
  direct access to their matched ranges. PassWall2 handles the difference
  between proxying and rejecting traffic. Direct TCP/UDP 53 and 853 stay blocked.
  Allowed destinations can see the ISP address. Ordinary HTTPS and DoH on an
  allowed destination are indistinguishable to this address filter.
- **Strict**: does not allow country ranges. Only configured numeric proxy
  transport destinations (exact IP, port, protocol), local devices, and limited
  link-maintenance DHCP/NDP traffic are permitted out of the router. No implicit
  direct DNS bootstrap; a node hostname must be pinned to numeric server
  addresses while keeping protocol-specific TLS SNI and Host settings.

Both active modes filter forwarded *and* locally generated/routed egress.
A proxy transport exception is not added to the forwarding chain. Do not list
public DNS resolvers, unrelated servers, or broad destinations as endpoints.
The exception is destination based rather than a process identity check: other
router-local programs could access that exact approved IP/port. An upstream
proxy itself necessarily sees the connection's source IP. This guard cannot
protect traffic avoiding the OpenWrt router or stop browser/application
identifiers. The router must remain the client's only Internet gateway.

## Configuration and prerequisites

Use **Services → PassWall2 Kill Switch**, from a wired local management client.
Set local Linux device names (default `br-lan`), not logical UCI interface names.
Never designate WAN, PPPoE, an upstream segment, or a VPN egress as trusted.
Other unlisted egress devices are restricted even when they are not called WAN.
Check that PassWall2 is actually proxying the desired TCP and UDP traffic.

### Shared Rule Manage in Smart

Use **Open Rule Manage** to edit the original rules in PassWall2. Assign them
on the selected shunt node. Save and apply in PassWall2. The guard listens for
its UCI reload event. Reload the guard explicitly after a CLI commit, external
node switch or GeoIP update that skips this event. Check status after changes.
Refresh in the panel only rereads the configuration. The helper returns rule
labels and lists, never node settings or credentials.

The view filters the active shunt group and shows Direct, Proxy, Block and
unresolved actions in their original order. An inherited action uses the
shunt default. No country is preselected. For example, an assigned Direct
rule can use `geoip:cn`, `geoip:ir`, literal addresses or CIDRs. GeoIP data
comes from the local PassWall2 asset directory. Use specific networks
(IPv4 /8 or narrower and IPv6 /16 or narrower). Invalid data or a failed
extraction invokes the restrictive fallback.

**Limits of the shared policy**. The kernel applies the first matching address
rule to direct egress. It cannot reproduce the engine's domain, geosite, source,
application protocol, inbound or port decisions. A domain alone never widens
direct access. A domain-only Direct site outside allowed IPs can fail. A domain
block on a shared allowed IP depends on PassWall2. Avoid overly broad Direct
ranges. Restricted Direct entries are skipped. Restricted exclusions can block
the entire specified range. An inverted exclusion fails closed. A Direct
default never opens the entire Internet. Non-shunt nodes and empty lists
grant no direct exceptions. Per-client ACL routing is outside this global
policy. The exact proxy transport exceptions remain separate in both modes.

Add every required node transport endpoint as `tcp,IP,port` or `udp,IP,port`.
Example only: `tcp,203.0.113.10,443`. IPv6 uses the same comma format, without
brackets. No endpoints are discovered by performing DNS lookups; unknown or changed
addresses fail closed. Add new permitted addresses *before* switching nodes.
Removing old permissions is recommended. These settings are local to the router;
do not commit live node addresses or credentials.

### Checking a node switch

An active guard reports firewall state only. Before testing, obtain a known
IPv4 address for a public HTTPS test site using the working connection.
Run `sh scripts/check-node.sh SITE SITE_IPV4` on the router before and after
each switch, substituting the website hostname and its address. Use a site
whose certificate is valid at that address. The script makes two requests
with curl, keeps certificate verification enabled and prints no response data.
It does not prove that the requests used a proxy. Verify the node sessions
and WAN traffic separately.

On OpenWrt 25.12.6 with PassWall2 26.11.3, the original shunt with a pinned
transport worked in Smart and Strict. After switching nodes, one alternate
failed name resolution while pinned HTTPS worked. Another also failed the
TLS handshake. Switching back recovered both checks under Strict. For DNS
failures, route the resolver through a working proxy and check whether it
needs a hostname to bootstrap. For TLS failures, verify node availability,
transport, port and SNI. Keep direct DNS blocked during diagnosis.

Reapply the guard after updating GeoIP data; the current version intentionally does not download country lists or run a periodic resolver.

The guard disables both software and hardware fw4 flow offloading and reloads
fw4 where necessary. It does not restore acceleration when disabled. Protection
cannot be guaranteed for a system with additional fast-path acceleration or
flowtables. Avoid enabling offloading while active. Any configuration involving
hardware accelerators, namespaces, other policy routing, bridges, or additional
gateways requires specific hardware testing. No kernel module or WLAN driver is modified.

Rules are replaced in a single nft transaction, in an independent table, rather
than monitoring the proxy process. Regular fw4 stop/restart only deletes its own
table; PassWall2 service stop does not control this guard. On boot the service
starts before standard firewall/network services and first loads a restrictive
guard. Missing GeoIP data or invalid settings cause a restrictive fallback and a
visible degraded state (Internet including proxy transport may be blocked).
Changing settings while already active may leave the preceding guard in force
until the atomic replacement; activation is only confirmed after the offload
checks. A privileged `nft flush ruleset`, disabled init service, failed kernel
rule installation, power-on boot race, or third-party fast path are **not**
guaranteed protected. Runtime status checks for the owned table and flowtables;
they do not prove zero leakage.

## Build and verification

The independent GitHub Actions workflow runs pure renderer checks, JS and shell
syntax checks, and **real IPv4/IPv6 traffic tests in isolated Linux namespaces**
before packaging. The tests simulate foreign/Direct addresses, blocked direct
DNS, router-only exact transport allowances, mode switching, and deletion of
unrelated firewall/proxy tables. They do not execute actual PassWall2, OpenWrt
service startup, Wi-Fi hardware, real TLS, or a physical router.

The standalone build downloads a pinned official 25.12.5 ImageBuilder
host APK tool, packages the files as noarch, and
signs the candidate using a transient build key. The artifact has the APK,
public key, SHA256SUMS and package metadata. The private key is destroyed; each
build has a different key. Review the workflow logs and verify the checksum and
public-key provenance before trusting a test artifact on a router. No signature
verification bypass is requested.

This workflow does not modify or flash a router. Tagged builds publish a **pre-release**, not a stable release, only after CI passes. The package is a review candidate until hardware tests pass.

For OpenWrt source trees, the included package Makefile is also provided as an experimental integration path. The current CI builds with the standalone APK script; SDK/Makefile integration is not yet independently verified.

## Required on-device acceptance checklist (wired local access, rollback ready)

1. Record OpenWrt and PassWall2 versions, Linux interface names and both flow
   offloading settings. Back up the router config offline. No WAN administration
   or remote-only first install.
2. Install trusted candidate with mode Disabled. Check that the existing proxy
   and direct routing still work. Configure trusted local interfaces and add
   numeric endpoints for every test node; check the proxy connects with correct SNI.
3. Enable Strict and confirm status states Active, actual table exists, no
   flowtable is present, and IPv4/IPv6 foreign connections and DNS go via the
   proxy or fail. Capture WAN packets independently during each following test;
   verify no unapproved destination/53/853 packet escapes.
4. Switch between nodes, stop/restart PassWall2, kill Xray/Sing-box, reload/
   restart fw4, change from Smart to Strict, and cold boot. Repeat both new and
   established TCP/UDP connections. Verify client-side direct DNS, DoT/DoQ, IPv6,
   and router-local DNS fallback fail closed. Test WAN DHCP and IPv6 NDP.
5. In Smart, verify known configured Direct addresses and proxy-only foreign
   destinations, plus behavior when referenced GeoIP data is missing. If the proxy is
   down, newly resolved Direct domains can fail (intentional).
6. Confirm local LuCI/SSH access throughout. Record packet-capture results
   without secrets. Do not claim a tested kill switch until all checks pass.

Emergency opt-out, only from the trusted local management connection:
```sh
uci set passwall2_killswitch.main.mode=off
uci commit passwall2_killswitch
/etc/init.d/passwall2-killswitch reload
```
If the service cannot apply the confirmed opt-out, an administrator can delete
only `nft delete table inet pw2ks`. This intentionally reopens direct access.
Do not delete the whole ruleset. Then repair the configuration before activation.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE). Contributions are welcome, including documented hardware and leak-test results with credentials and live node addresses removed.

[راهنمای فارسی](README.fa.md)
