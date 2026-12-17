#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Run only on an isolated Linux test host with root, iproute2, nftables,
# iputils-ping, netcat-openbsd and Python 3. Host networking is not modified.
set -Eeuo pipefail
trap 'rc=$?; echo "Network test failed at line $LINENO: $BASH_COMMAND (exit $rc)" >&2' ERR
set -x
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RENDER="$ROOT/root/usr/libexec/passwall2-killswitch/render"
tmp=$(mktemp -d)
R="pw2ks-r-$$"; L="pw2ks-l-$$"; W="pw2ks-w-$$"
cleanup() {
  for ns in "$R" "$L" "$W"; do
    ip netns pids "$ns" 2>/dev/null | xargs -r kill 2>/dev/null || true
    ip netns del "$ns" 2>/dev/null || true
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
for ns in "$R" "$L" "$W"; do ip netns add "$ns"; done
ip link add "ksl$$" type veth peer name "ksr$$"
ip link set "ksl$$" netns "$L"; ip link set "ksr$$" netns "$R"
ip link add "ksw$$" type veth peer name "ksn$$"
ip link set "ksw$$" netns "$W"; ip link set "ksn$$" netns "$R"
ip -n "$L" link set "ksl$$" name eth0; ip -n "$W" link set "ksw$$" name eth0
ip -n "$R" link set "ksr$$" name lan0; ip -n "$R" link set "ksn$$" name wan0
for ns in "$R" "$L" "$W"; do ip -n "$ns" link set lo up; done
for pair in "$R lan0" "$R wan0" "$L eth0" "$W eth0"; do
  read -r ns dev <<< "$pair"; ip -n "$ns" link set "$dev" up
done
ip -n "$L" addr add 192.0.2.2/24 dev eth0
ip -n "$R" addr add 192.0.2.1/24 dev lan0
ip -n "$R" addr add 198.51.100.1/24 dev wan0
ip -n "$W" addr add 198.51.100.2/24 dev eth0
ip -n "$W" addr add 203.0.113.8/32 dev lo
ip -n "$L" route add default via 192.0.2.1
ip -n "$R" route add 203.0.113.8/32 via 198.51.100.2
ip -n "$W" route add 192.0.2.0/24 via 198.51.100.1
ip -n "$L" -6 addr add 2001:db8:1::2/64 dev eth0 nodad
ip -n "$R" -6 addr add 2001:db8:1::1/64 dev lan0 nodad
ip -n "$R" -6 addr add 2001:db8:ff::1/64 dev wan0 nodad
ip -n "$W" -6 addr add 2001:db8:ff::2/64 dev eth0 nodad
ip -n "$W" -6 addr add 2001:db8:2::8/128 dev lo nodad
ip -n "$L" -6 route add default via 2001:db8:1::1
ip -n "$R" -6 route add 2001:db8:2::8/128 via 2001:db8:ff::2
ip -n "$W" -6 route add 2001:db8:1::/64 via 2001:db8:ff::1
ip netns exec "$R" sysctl -qw net.ipv4.ip_forward=1 net.ipv6.conf.all.forwarding=1
# Pin only the synthetic lab neighbors to avoid link-local DAD/NDP timing races
# on CI runners. Dynamic WAN NDP remains an on-device acceptance test.
mac() { ip -n "$1" -o link show dev "$2" | awk '{ for(i=1;i<NF;i++) if($i=="link/ether") {print $(i+1); exit} }'; }
ip -n "$L" -6 neigh replace 2001:db8:1::1 lladdr "$(mac "$R" lan0)" nud permanent dev eth0
ip -n "$R" -6 neigh replace 2001:db8:1::2 lladdr "$(mac "$L" eth0)" nud permanent dev lan0
ip -n "$R" -6 neigh replace 2001:db8:ff::2 lladdr "$(mac "$W" eth0)" nud permanent dev wan0
ip -n "$W" -6 neigh replace 2001:db8:ff::1 lladdr "$(mac "$R" wan0)" nud permanent dev eth0
# TCP listeners for proxy transport and DNS/DoT; UDP echo tests below.
cat > "$tmp/server.py" <<'PY'
import socket, selectors
sel = selectors.DefaultSelector()
for fam, addr in [(socket.AF_INET,"0.0.0.0"), (socket.AF_INET6,"::")]:
    for port in (53,443,853):
        for typ in (socket.SOCK_STREAM,socket.SOCK_DGRAM):
            s = socket.socket(fam,typ)
            if fam == socket.AF_INET6: s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
            s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
            s.bind((addr,port))
            if typ == socket.SOCK_STREAM: s.listen()
            sel.register(s,selectors.EVENT_READ,typ)
while True:
    for key,_ in sel.select():
        if key.data == socket.SOCK_STREAM:
            conn,_ = key.fileobj.accept(); conn.close()
        else:
            data,peer = key.fileobj.recvfrom(1024)
            key.fileobj.sendto(data,peer)
PY
ip netns exec "$W" python3 "$tmp/server.py" &
sleep 1
call() { local ns=$1; shift; ip netns exec "$ns" "$@"; }
deny() { if "$@"; then echo "Unexpected success: $*" >&2; exit 1; fi; }
ping4() { call "$1" ping -4 -c 1 -W 2 "$2"; }
ping6() { call "$1" ping -6 -c 1 -W 2 "$2"; }
tcp4() { call "$1" nc -4 -z -w 1 "$2" "$3"; }
tcp6() { call "$1" nc -6 -z -w 1 "$2" "$3"; }
udp() {
  call "$1" python3 -c 'import socket,sys; a=sys.argv[1]; s=socket.socket(socket.AF_INET6 if ":" in a else socket.AF_INET,socket.SOCK_DGRAM); s.settimeout(1); s.sendto(b"probe",(a,int(sys.argv[2]))); assert s.recv(16)==b"probe"' "$2" "$3"
}
printf 'lan0\n' > "$tmp/devices"
printf 'tcp,198.51.100.2,443\nudp,2001:db8:ff::2,443\n' > "$tmp/endpoints"
printf '203.0.113.0/24\n' > "$tmp/set1_4"
printf '2001:db8:2::/48\n' > "$tmp/set1_6"
printf '1 accept all\n' > "$tmp/plan"
apply() {
  "$RENDER" "$1" "$tmp/devices" "$tmp/endpoints" "$tmp" > "$tmp/rules"
  call "$R" nft -c -f "$tmp/rules"
  call "$R" nft -f "$tmp/rules"
}
# Verify routes and listeners work before installing the guard.
ping4 "$L" 198.51.100.2; ping6 "$L" 2001:db8:ff::2
tcp4 "$L" 203.0.113.8 53; udp "$L" 2001:db8:2::8 53
apply smart
ping4 "$L" 203.0.113.8; ping6 "$L" 2001:db8:2::8
deny ping4 "$L" 198.51.100.2; deny ping6 "$L" 2001:db8:ff::2
deny tcp4 "$L" 198.51.100.2 443; deny tcp4 "$L" 203.0.113.8 53
deny udp "$L" 2001:db8:2::8 53; deny tcp6 "$R" 2001:db8:2::8 853
tcp4 "$R" 198.51.100.2 443; udp "$R" 2001:db8:ff::2 443
deny tcp4 "$R" 198.51.100.2 853
apply strict
deny ping4 "$L" 203.0.113.8; deny ping6 "$L" 2001:db8:2::8
deny tcp4 "$R" 203.0.113.8 443; deny udp "$L" 2001:db8:ff::2 443
tcp4 "$R" 198.51.100.2 443; udp "$R" 2001:db8:ff::2 443
# Independent table survives a simulated service/firewall table teardown.
call "$R" nft add table inet fw4
call "$R" nft add table inet passwall2_mock
call "$R" nft delete table inet fw4
call "$R" nft delete table inet passwall2_mock
deny ping4 "$L" 198.51.100.2
apply smart
ping4 "$L" 203.0.113.8
# A more specific Proxy or Block entry precedes the broad Direct range.
printf '203.0.113.8/32\n' > "$tmp/set2_4"
printf '2001:db8:2::8/128\n' > "$tmp/set2_6"
printf '2 drop all\n1 accept all\n' > "$tmp/plan"
apply smart
deny ping4 "$L" 203.0.113.8
deny ping6 "$R" 2001:db8:2::8
printf '1 accept all\n2 drop all\n' > "$tmp/plan"
apply smart
ping4 "$L" 203.0.113.8
ping6 "$R" 2001:db8:2::8
: > "$tmp/plan"
apply smart
deny ping4 "$L" 203.0.113.8
echo 'Kernel namespace traffic checks passed'
