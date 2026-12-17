#!/bin/sh
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/curl" <<'EOF'
#!/bin/sh
case "$*" in
  *"--resolve example.com:443:192.0.2.1"*) exit "$PINNED";;
  *) exit "$NORMAL";;
esac
EOF
chmod +x "$tmp/curl"
export PATH="$tmp:$PATH"
check() {
  rc=0
  output=$(NORMAL="$1" PINNED="$2" sh scripts/check-node.sh example.com 192.0.2.1) || rc=$?
  [ "$rc" = "$3" ]
  printf '%s\n' "$output" | grep -q "$4"
}
check 0 0 0 'Both HTTPS'
check 6 0 1 'Name resolution failed'
check 6 35 1 'Pinned HTTPS also failed'
check 0 35 1 'Normal HTTPS works'
check 28 0 1 'Only pinned HTTPS works'
if sh scripts/check-node.sh example.com 192.0.2.999; then exit 1; fi
