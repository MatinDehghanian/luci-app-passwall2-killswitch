#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Compare the same HTTPS request with and without local name resolution.
set -eu
[ "$#" = 2 ] || { echo "Usage: sh check-node.sh website.example known-website-IPv4" >&2; exit 2; }
host=$1
ip=$2
case "$host" in ''|*[!a-zA-Z0-9.-]*|-*|.*) exit 2;; esac
printf '%s\n' "$ip" | awk -F. '
  NF != 4 { exit 1 }
  { for (i=1;i<=4;i++) if ($i !~ /^[0-9]+$/ || length($i)>3 || $i>255) exit 1 }
  END { if (NR != 1) exit 1 }
' || exit 2
command -v curl >/dev/null || exit 2
probe() {
  curl -q --noproxy '*' -4 --silent --output /dev/null --connect-timeout 4 --max-time 8 \
    "$@" "https://$host/" 2>/dev/null
}
normal=0
pinned=0
probe || normal=$?
probe --resolve "$host:443:$ip" || pinned=$?
printf 'HTTPS curl exit codes (normal %s, pinned %s)\n' "$normal" "$pinned"
case "$normal,$pinned" in
  0,0) echo "Both HTTPS checks passed.";;
  6,0) echo "Name resolution failed. Check proxied DNS and resolver bootstrap." ; exit 1;;
  0,*) echo "Normal HTTPS works. Recheck the website address used for pinning." ; exit 1;;
  *,0) echo "Only pinned HTTPS works. Check DNS answers and routing." ; exit 1;;
  *) echo "Pinned HTTPS also failed. Check the website address, node transport, TLS and allowed endpoints." ; exit 1;;
esac
