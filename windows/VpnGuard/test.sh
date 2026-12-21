#!/bin/bash
set -eu
[[ $(readlink /proc/self/ns/net) != $(readlink /proc/1/ns/net) ]] || exit 1
source <(sed -n '/^apply() {/,/^if \[\[ /{ /^if /!p; }' "$1")
addr=192.0.2.3
ip link set lo up
for dev in eth7 eth8; do
    ip link add "$dev" type dummy
    ip link set "$dev" up
done
ip addr add $addr/32 dev eth7
ip addr add 198.51.100.2/24 dev eth8
ip route add default dev eth7
apply eth7
send() { echo hi > /dev/udp/"$1"/443 2>/dev/null || true; }
drops() { nft list table inet teamlead_vpn | grep "counter packets $1 "; }
send 203.0.113.1
drops 0
send 198.51.100.4
drops 1
ip link del eth7
ip route add default dev eth8
send 203.0.113.1
drops 2
apply ''
send 203.0.113.1
drops 1
ip -6 addr add 2001:db8::2/64 dev eth8 nodad
ip -6 route add default dev eth8
send 2001:db8:1::1
drops 2
