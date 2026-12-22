#!/bin/bash
# Sourced by guard.sh. No data from a VPN configuration is executed.
home=/private/var/db/org.claudereset.vpnguard
job=/Library/LaunchDaemons/org.claudereset.vpnguard.plist
panel='/Applications/VPN Guard.command'
runtime=/var/run/org.claudereset.vpnguard.live

wireguard_id() {
    local id
    id=$(scutil --nc list | awk '/\(Connected\)/ && /com[.]wireguard[.]macos/ {
        for(i=1;i<=NF;i++) if(length($i)==36 && $i ~ /^[0-9A-Fa-f-]+$/) {print $i;break}
    }')
    [[ $id =~ ^[0-9a-fA-F-]{36}$ ]] || return 1
    printf '%s\n' "$id"
}
address_of() {
    local ip
    ip=$(ifconfig "$1" | awk '$1=="inet" {print $2}')
    [[ $ip =~ ^[0-9.]+$ ]] && valid_peer "$ip:1" || return 1
    printf '%s\n' "$ip"
}
profile_iface() {
    local nic mapped
    nic=$(tunnel) || return 1
    [[ $(address_of "$nic") == "$local_ip" && $(wireguard_id) == "$profile" ]] || return 1
    mapped=$(printf 'show State:/Network/Service/%s/IPv4\n' "$profile" | scutil | awk '$1=="InterfaceName" {print $3}')
    [[ -z $mapped || $mapped == "$nic" ]] || return 1
    printf '%s\n' "$nic"
}
live_rules() {
    local nic=$1
    [[ $endpoint =~ ^[0-9.]+:[0-9]+$ && $local_ip =~ ^[0-9.]+$ ]] || return 1
    valid_peer "$endpoint" && valid_peer "$local_ip:1" || return 1
    echo 'pass out quick on lo0 all no state'
    if [[ $nic != locked ]]; then
        [[ $nic =~ ^utun[0-9]+$ ]] || return 1
        echo "pass out quick on $nic inet from $local_ip to any no state"
    fi
    echo 'pass out quick inet proto udp from any port 68 to any port 67 no state'
    echo "pass out quick inet proto udp from any to ${endpoint%:*} port ${endpoint##*:} no state"
    echo 'block drop out quick all'
}
anchor_active() { pfctl -sr 2>/dev/null | grep -Fq "anchor \"$anchor\""; }
pf_enabled() { pfctl -si 2>/dev/null | grep -q '^Status: Enabled'; }
load_mode() {
    local mode=$1 generated
    generated=$(live_rules "$mode") || return 1
    pfctl -a "$anchor" -f - <<< "$generated" || return 1
    printf '%s\n' "$mode" > "$runtime/mode"
}
acquire_pf() {
    local ref token
    if [[ -s $runtime/token ]] && pf_enabled; then return 0; fi
    ref=$(pfctl -E 2>&1) || return 1
    token=$(printf '%s\n' "$ref" | awk '/Token/ {print $NF; exit}')
    [[ $token =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$token" > "$runtime/token"
}
sync_mode() {
    local target current
    target=$(profile_iface) || target=locked
    current=$(cat "$runtime/mode" 2>/dev/null || true)
    if [[ $target != "$current" ]] || ! pfctl -a "$anchor" -sr 2>/dev/null | grep -q 'block drop out quick'; then
        load_mode "$target" || { load_mode locked; return 1; }
    fi
}
serve() {
    umask 077
    read -r profile local_ip endpoint < "$home/profile"
    [[ $profile =~ ^[0-9a-fA-F-]{36}$ ]] || fail 'Invalid profile'
    mkdir -p "$runtime"
    trap 'exit 0' TERM INT
    # macOS attaches the empty anchor from pf.conf at boot. Never reload the main rules.
    while ! anchor_active; do sleep 2; done
    load_mode locked
    acquire_pf
    while true; do
        if anchor_active; then
            acquire_pf
            sync_mode
        else
            rm -f "$runtime/mode"
        fi
        sleep 2
    done
}
write_plist() {
    cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$anchor</string>
<key>ProgramArguments</key><array>
<string>/bin/bash</string><string>$home/guard.sh</string><string>serve</string>
</array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ThrottleInterval</key><integer>5</integer>
</dict></plist>
PLIST
}
owned_conf() {
    [[ -f $backup && ! -L $backup && -f $conf && ! -L $conf ]] &&
        { cat "$backup"; printf '\nanchor "%s"\n' "$anchor"; } | cmp -s - "$conf"
}
status_live() {
    [[ -f $home/profile ]] || { echo 'Постоянный режим не установлен.'; return 0; }
    echo 'Постоянный режим установлен.'
    anchor_active || { echo 'Правила ещё не подключены. Перезагрузите Mac. До проверки защита не подтверждена.'; return 1; }
    launchctl print "system/$anchor" 2>/dev/null | grep -q 'state = running' || { echo 'Служба не запущена.'; return 1; }
    pf_enabled && pfctl -a "$anchor" -sr | grep -q 'block drop out quick' || { echo 'Блокировка не подтверждена.'; return 1; }
    local current profile local_ip endpoint
    read -r profile local_ip endpoint < "$home/profile"
    current=$(cat "$runtime/mode" 2>/dev/null || true)
    if [[ $current == locked ]]; then echo 'Прямой выход заблокирован. Ожидаю выбранный профиль WireGuard.'
    elif [[ -n $current && $(profile_iface) == "$current" ]]; then echo "Правила активны. Подключён $current."
    else echo 'Туннель меняется. Проверьте состояние ещё раз.'; return 1; fi
}
remove_files() {
    rm -f "$job" "$panel" "$home/guard.sh" "$home/persistent.sh" "$home/profile" "$home/job.plist"
    rmdir "$home"
}
cleanup_live() {
    if launchctl print "system/$anchor" >/dev/null 2>&1; then
        launchctl bootout "system/$anchor" || return 1
    fi
    if [[ -d $runtime ]]; then
        pfctl -a "$anchor" -F rules || return 1
        if [[ -s $runtime/token ]]; then
            pfctl -X "$(cat "$runtime/token")" || return 1
        fi
        rm -f "$runtime/token" "$runtime/mode"
        rmdir "$runtime" || return 1
    fi
}
rollback_install() {
    echo 'Установка прервана. Отменяю изменения.'
    cleanup_live || { echo 'Не удалось снять правила. Используйте пункт 3.'; return 1; }
    if [[ $prepared == yes ]] && owned_conf; then mv -f "$backup" "$conf"; fi
    remove_files
}
install_live() {
    local nic profile local_ip endpoint answer generated old mode
    prepared=no
    [[ -z ${SSH_CONNECTION:-} && -z ${SSH_TTY:-} ]] || fail 'Запускайте локально.'
    [[ ! -e $state && ! -e $runtime ]] || fail 'Сначала снимите предыдущие правила.'
    for old in "$home" "$job" "$panel"; do
        [[ ! -e $old && ! -L $old ]] || fail 'Установка уже существует или путь занят. Проверьте состояние.'
    done
    if launchctl print "system/$anchor" >/dev/null 2>&1; then fail 'Служба уже установлена.'; fi
    nic=$(tunnel) || fail 'Нужен один активный VPN для всего IPv4.'
    profile=$(wireguard_id) || fail 'Не удалось выбрать единственный профиль WireGuard из приложения для macOS.'
    local_ip=$(address_of "$nic") || fail 'Нужен один внутренний IPv4 туннеля.'
    [[ $(profile_iface) == "$nic" ]] || fail 'Маршрут и профиль не совпали.'
    if [[ -e $backup ]] || anchor_active; then
        owned_conf || fail 'Настройки PF отличаются от подготовленных VPN Guard.'
    fi
    if anchor_active; then
        old=$(pfctl -a "$anchor" -sr) || fail 'Не удалось проверить правила.'
        [[ -z $old ]] || fail 'Группа PF уже занята.'
    fi
    echo "WireGuard найден на $nic. Введите Endpoint из профиля в формате IPv4:порт. Ключи не нужны."
    read -r endpoint
    [[ $endpoint =~ ^[0-9.]+:[0-9]+$ ]] && valid_peer "$endpoint" || fail 'Поддерживается один постоянный IPv4 и UDP-порт.'
    for mode in locked "$nic"; do
        generated=$(live_rules "$mode") || fail 'Неверные параметры.'
        pfctl -n -a "$anchor" -f - <<< "$generated"
    done
    echo 'Без выбранного VPN интернет будет заблокирован, включая IPv6 и локальную сеть.'
    echo 'Будут добавлены группа в /etc/pf.conf, автозапуск и VPN Guard.command в Программах.'
    echo 'Для отмены нажмите Enter. Установка с правами администратора — введите ON.'
    read -r answer
    [[ $answer == ON ]] || return 0
    [[ $(profile_iface) == "$nic" ]] || fail 'Профиль изменился.'
    umask 077
    mkdir "$home"
    trap 'rollback_install' EXIT
    trap 'exit 1' INT TERM HUP
    install -m 700 "$source_dir/guard.sh" "$home/guard.sh"
    install -m 700 "$source_dir/persistent.sh" "$home/persistent.sh"
    printf '%s %s %s\n' "$profile" "$local_ip" "$endpoint" > "$home/profile"
    write_plist > "$home/job.plist"
    plutil -lint "$home/job.plist"
    install -m 755 "$source_dir/Control.command" "$panel"
    if ! owned_conf; then
        prepared=yes
        ( prepare_anchor prepare confirmed )
        owned_conf || fail 'Не удалось подтвердить запись конфигурации.'
    fi
    install -m 644 "$home/job.plist" "$job"
    launchctl bootstrap system "$job"
    if anchor_active; then
        sleep 4
        status_live
    else
        echo 'Установлено. Защита пока не действует. Перезагрузите Mac, подключите WireGuard и проверьте состояние.'
    fi
    trap - EXIT INT TERM HUP
    echo 'Управление и отключение без интернета — Программы → VPN Guard.command.'
}
uninstall_live() {
    local answer
    [[ -f $home/profile ]] || fail 'Постоянный режим не установлен.'
    echo 'Прямой выход в сеть станет возможен. Для отключения и удаления введите OFF.'
    read -r answer
    [[ $answer == OFF ]] || return 0
    cleanup_live || fail 'Не удалось снять правила. Файлы восстановления сохранены.'
    if owned_conf; then
        pfctl -nf "$backup"
        mv -f "$backup" "$conf"
    else
        echo 'pf.conf изменён отдельно. Оставляю файл и резервную копию для ручной проверки.'
    fi
    remove_files
    echo 'Служба и блокировка сняты. После перезагрузки пустая группа исчезнет при восстановленном pf.conf.'
}
verify_live() {
    local profile local_ip endpoint nic answer
    status_live
    read -r profile local_ip endpoint < "$home/profile"
    nic=$(profile_iface) || fail 'Подключите выбранный профиль и повторите.'
    echo 'Будут отправлены запросы к Cloudflare. При утечке сервис может увидеть прямой IP.'
    echo 'Закройте рабочие приложения. Для проверки введите GUIDE. Защита останется включённой.'
    read -r answer
    [[ $answer == GUIDE ]] || return 0
    test_connection
}
