#!/bin/bash
set -eu
cd "$(dirname "$0")"
source ./guard.sh
route_if() { if [[ $1 == 1.1.1.1 ]]; then echo "$one"; else echo "$two"; fi; }
one=utun3; two=utun3
[[ $(tunnel) == utun3 ]]
two=en0
if tunnel; then exit 1; fi
one=en0
if tunnel; then exit 1; fi
one=utun2; two=utun5
if tunnel; then exit 1; fi
for bad in 0.1.1.1:42 127.0.0.1:22 300.1.2.3:10 1.2.3.4:0 1.2.3.4:65536 1.2.3.4:005 'host:123' '1.2.3.4:80;foo' '1.2.3.4:5 6'; do
    if rules utun1 "$bad"; then exit 1; fi
done
if rules en0 192.0.2.5:51820; then exit 1; fi
out=$(rules utun11 192.0.2.5:51820)
grep -q 'on utun11 inet' <<< "$out"
grep -q 'to 192.0.2.5 port 51820' <<< "$out"
[[ $(tail -1 <<< "$out") == 'block drop out quick all' ]]
echo 'OK: route selection, endpoint validation, PF generation'
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
conf=$tmpdir/pf.conf
backup=$tmpdir/backup
state=$tmpdir/state
one=utun3; two=utun3
sw_vers() { echo mock; }
pfctl() {
    echo "$*" >> "$tmpdir/calls"
    case "$*" in
        "-n -a $anchor -f -")
            cat > "$tmpdir/input"
            [[ ${reject:-no} == no ]] ;;
        -nf*) return 0 ;;
        -sr) if [[ -f $backup ]]; then echo "anchor \"$anchor\" all"; fi ;;
        "-a $anchor -sr") if [[ -f $state/loaded ]]; then echo 'block drop out quick all'; fi ;;
        -E) echo "Token : 123" ;;
        "-X 123"|"-a $anchor -F rules"|"-n -a $anchor -f "*|"-a $anchor -f "*) return 0 ;;
        *) return 1 ;;
    esac
}
printf 'anchor "com.apple/*"\nload anchor "com.apple" from "/etc/pf.anchors/com.apple"\n' > "$conf"
cp "$conf" "$tmpdir/original"
diagnose
grep -Fq 'on utun3 inet' "$tmpdir/input"
[[ $(wc -l < "$tmpdir/calls") -eq 1 ]]
reject=yes
if ( wizard <<< PREPARE ); then exit 1; fi
[[ ! -e $backup && ! -d $state ]]
cmp "$conf" "$tmpdir/original"
reject=no
( wizard <<< PREPARE )
grep -Fq "$anchor" "$conf"
( wizard <<< $'192.0.2.1:51820\nTEST\n' )
[[ ! -d $state ]]
grep -Fxq -- "-a $anchor -F rules" "$tmpdir/calls"
grep -Fxq -- "-X 123" "$tmpdir/calls"
echo '# another change' >> "$conf"
if ( prepare_anchor restore <<< RESTORE ) 2>/dev/null; then exit 1; fi
sed '$d' "$conf" > "$tmpdir/expected"
mv "$tmpdir/expected" "$conf"
( prepare_anchor restore <<< RESTORE )
cmp "$conf" "$tmpdir/original"
echo 'OK: prepare, trial cleanup, change detection and restore (mock PF)'

# No live HTTP or system route changes.
nic=utun3
probe() { [[ $one == utun3 || ${leak:-no} == yes ]]; }
steps=0
wait_step() {
    steps=$((steps+1))
    if [[ $steps == 1 ]]; then one=en0; two=en0; else one=utun3; two=utun3; fi
}
test_connection > "$tmpdir/report"
grep -q 'без HTTP-ответа' "$tmpdir/report"
grep -q 'восстановлена' "$tmpdir/report"
steps=0
leak=yes
test_connection > "$tmpdir/report"
grep -q 'ПРОВАЛ' "$tmpdir/report"
echo 'OK: simulated tunnel drop, leak detection, reconnect'
