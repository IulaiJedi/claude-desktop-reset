#!/bin/bash
set -eu
cd "$(dirname "$0")"
source ./guard.sh
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
conf=$d/pf.conf
backup=$d/backup
job=$d/guard.plist
panel="$d/VPN Guard.command"
home=$d/private
runtime=$d/live
state=$d/trial
printf 'anchor "com.apple/*"\nload anchor "com.apple" from "/etc/pf.anchors/com.apple"\n' > "$conf"
cp "$conf" "$d/original"
id=01020304-0102-0102-0102-010203040506
current_id=$id
mock_ip=10.10.1.3
adapter=utun4
mapped_if=$adapter
route_if() { echo "$adapter"; }
ifconfig() { echo " inet $mock_ip --> $mock_ip netmask 0xffffffff"; }
scutil() {
    if [[ ${1:-} == --nc ]]; then echo "* (Connected) $current_id VPN (com.wireguard.macos)"; else echo "InterfaceName : $mapped_if"; fi
}
pfctl() {
    case "$*" in
        -nf*|"-n -a $anchor -f -") return 0 ;;
        -sr) if [[ -e $d/boot && -f $backup ]]; then echo "anchor \"$anchor\" all"; fi ;;
        "-a $anchor -sr") if [[ -f $d/active ]]; then cat "$d/active"; fi ;;
        "-a $anchor -f -") cat > "$d/active" ;;
        "-a $anchor -F rules") rm -f "$d/active" ;;
        -E) echo "Token : 456"; echo 1 >> "$d/enable" ;;
        -si) echo "Status: Enabled" ;;
        "-X 456") touch "$d/released" ;;
        *) echo "Unexpected pfctl $*" >&2; return 1 ;;
    esac
}
launchctl() {
    case $1 in
        bootstrap) [[ ${bad:-no} == no ]] || return 1; touch "$d/service" ;;
        print) [[ -e $d/service ]] || return 1; echo 'state = running' ;;
        bootout) rm "$d/service" ;;
        *) return 1 ;;
    esac
}
plutil() {
    if [[ $(uname -s) == Darwin ]]; then /usr/bin/plutil "$@"; else
        python3 -c 'import plistlib,sys; assert plistlib.load(open(sys.argv[1],"rb"))["KeepAlive"]' "$2"
    fi
}
( install_live <<< $'192.0.2.3:51820\n\n' )
[[ ! -e $job && ! -e $backup ]]
bad=yes
set +e
( set -e; install_live <<< $'192.0.2.3:51820\nON' )
rc=$?
set -e
[[ $rc -ne 0 && ! -e $home && ! -e $job && ! -e $backup && ! -e $panel ]]
cmp "$conf" "$d/original"
bad=no
( install_live <<< $'192.0.2.3:51820\nON' )
[[ -x $panel && -f $home/profile && -e $job && -e $d/service ]]
owned_conf
if status_live; then exit 1; fi
touch "$d/boot"
mkdir "$runtime"
read -r profile local_ip endpoint < "$home/profile"
load_mode locked
acquire_pf
acquire_pf
[[ $(wc -l < "$d/enable") -eq 1 ]]
sync_mode
status_live
grep -q 'on utun4 inet from 10.10.1.3' "$d/active"
adapter=en0
sync_mode
! grep 'on utun' "$d/active"
[[ $(cat "$runtime/mode") == locked ]]
adapter=utun8
sync_mode
[[ $(cat "$runtime/mode") == locked ]]
mapped_if=utun8
sync_mode
grep -q 'on utun8 inet from 10.10.1.3' "$d/active"
mock_ip=10.10.2.4
sync_mode
[[ $(cat "$runtime/mode") == locked ]]
mock_ip=10.10.1.3
current_id=11020304-0102-0102-0102-010203040506
sync_mode
[[ $(cat "$runtime/mode") == locked ]]
current_id=$id
sync_mode
grep -q 'utun8' "$d/active"
rm "$d/active"
sync_mode
grep -q 'utun8' "$d/active"
( uninstall_live <<< OFF )
[[ -e $d/released && ! -e $job && ! -e $panel && ! -e $home && ! -e $d/service && ! -e $runtime && ! -e $d/active ]]
cmp "$d/original" "$conf"
echo 'OK: boot, restore, locked mode, reconnect, unrelated VPN rejection, rule reload'
