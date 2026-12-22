#!/bin/bash
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
file=/usr/local/sbin/teamlead-vpn
unit=/etc/systemd/system/teamlead-vpn.service
case "$1" in
off)
    if [[ -e $unit ]]; then
        grep -qs "ExecStart=$file " "$unit" || exit 1
        systemctl disable --now teamlead-vpn.service
    fi
    if nft list table inet teamlead_vpn >/dev/null 2>&1; then nft delete table inet teamlead_vpn; fi
    if grep -qs 'teamlead_vpn' "$file"; then rm -f "$file"; fi
    if grep -qs "ExecStart=$file " "$unit"; then rm -f "$unit"; fi
    systemctl daemon-reload
    exit ;;
status)
    if [[ ! -e $unit ]]; then echo "Ubuntu guard service not installed"; else
        systemctl is-enabled teamlead-vpn.service || true
        systemctl is-active teamlead-vpn.service || true
    fi
    nft list table inet teamlead_vpn || echo "Ubuntu guard table unavailable"
    exit ;;
check|on|run) ;;
*) exit 2 ;;
esac
addr=$2
[[ $addr =~ ^[0-9]+(\.[0-9]+){3}$ ]] || exit 2
detect() {
    ip -o -4 addr show | awk -v a="$addr" 'index($4,a"/")==1 && $2~/^eth[0-9]+$/ {print $2}'
}
apply() {
    local dev=$1 allow=''
    if [[ $dev =~ ^eth[0-9]+$ ]]; then
        allow="oifname \"$dev\" ip saddr $addr accept"
    fi
    nft "${@:2}" -f - <<RULES
add table inet teamlead_vpn
delete table inet teamlead_vpn
table inet teamlead_vpn {
 chain egress {
  type filter hook postrouting priority 110; policy drop;
  oifname "lo" accept
  oifname "loopback0" ip saddr 127.0.0.1 ip daddr 127.0.0.1 accept
  oifname "tailscale0" ip daddr 100.100.100.100 meta l4proto { tcp, udp } th dport 53 accept
  $allow
  counter drop
 }
}
RULES
}
if [[ $1 == run ]]; then
    apply ''
    last=''
    while true; do
        current=$(detect)
        if [[ $current != "$last" ]] || ! nft list table inet teamlead_vpn >/dev/null 2>&1; then
            apply "$current"
            last=$current
        fi
        sleep 2
    done
fi
[[ $(cat /proc/1/comm) == systemd ]] || { echo "WSL requires systemd"; exit 1; }
[[ $(/usr/bin/wslinfo --networking-mode) == mirrored ]] || { echo "WSL requires mirrored networking"; exit 1; }
dev=$(detect)
[[ $dev =~ ^eth[0-9]+$ ]] || { echo 'No unique mirrored tunnel with this address'; exit 1; }
ip route get 1.1.1.1 | grep -q "dev $dev " || exit 1
apply "$dev" -c
apply '' -c
echo "WSL $dev rules validated"
[[ $1 == on ]] || exit 0
[[ ! -e $file && ! -e $unit ]] || exit 1
if nft list table inet teamlead_vpn >/dev/null 2>&1; then echo "Guard table already exists"; exit 1; fi
trap 'bash "$0" off' ERR
install -m 755 "$0" "$file"
cat > "$unit" <<UNIT
[Unit]
Description=Ubuntu VPN guard
DefaultDependencies=no
After=local-fs.target
Before=network-pre.target
Wants=network-pre.target
[Service]
ExecStart=$file run $addr
Restart=always
RestartSec=1
[Install]
WantedBy=sysinit.target
UNIT
systemctl daemon-reload
systemctl enable --now teamlead-vpn.service
sleep 3
systemctl is-active teamlead-vpn.service
nft list table inet teamlead_vpn | grep -F "$addr"
