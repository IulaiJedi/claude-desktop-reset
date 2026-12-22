#!/bin/bash
# macOS /bin/bash 3.2. Only a dedicated, pre-attached PF anchor is writable here.
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH LC_ALL=C
source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$source_dir/persistent.sh"
anchor=org.claudereset.vpnguard
state=/var/run/org.claudereset.vpnguard
conf=/etc/pf.conf
backup=/etc/pf.conf.claudereset-original
fail() { echo "VPN Guard: $*" >&2; exit 1; }
route_if() { route -n get "$1" 2>/dev/null | awk '$1=="interface:"{print $2; exit}'; }
tunnel() {
    local a b
    a=$(route_if 1.1.1.1)
    b=$(route_if 208.67.222.222)
    [[ $a =~ ^utun[0-9]+$ && $a == "$b" ]] || return 1
    printf '%s\n' "$a"
}
valid_peer() {
    printf '%s\n' "$1" | awk -F '[.:]' '
    NF != 5 {exit 1}
    {for(i=1;i<=5;i++) if($i !~ /^(0|[1-9][0-9]*)$/ || $i+0 > (i==5?65535:255)) exit 1}
    $1==0 || $1==127 || $1>=224 || $5==0 {exit 1}'
}
rules() {
    local iface=$1 endpoint=$2
    [[ $iface =~ ^utun[0-9]+$ && $endpoint =~ ^[0-9.]+:[0-9]+$ ]] && valid_peer "$endpoint" || return 1
    cat <<RULES
pass out quick on lo0 all no state
pass out quick on $iface inet all no state
pass out quick inet proto udp from any port 68 to 255.255.255.255 port 67 no state
pass out quick inet proto udp from any to ${endpoint%:*} port ${endpoint##*:} no state
block drop out quick all
RULES
}
check_rules() {
    local sample result
    sample=$(rules "$1" 192.0.2.10:51820) || return 1
    # Feed the exact production template to PF in parse-only mode.
    if result=$(pfctl -n -a "$anchor" -f - <<< "$sample" 2>&1); then return 0; fi
    if [[ $EUID -ne 0 && ( $result == *"Permission denied"* || $result == *"Operation not permitted"* || $result == *"must be root"* ) ]]; then
        echo 'macOS требует права для проверки синтаксиса PF. Правила загружены не будут.'
        sudo pfctl -n -a "$anchor" -f - <<< "$sample" && return 0
    else
        printf '%s\n' "$result" >&2
    fi
    return 1
}
diagnose() {
    echo "macOS $(sw_vers -productVersion), $(uname -m)"
    local nic
    nic=$(tunnel) || { echo 'Проверка остановлена. Подключите один VPN для всего IPv4. Системный прокси не подходит.'; return 1; }
    echo "Оба маршрута IPv4 идут через $nic."
    check_rules "$nic" || { echo 'Проверка PF не пройдена. Настройки не изменены.'; return 1; }
    echo 'Проверка пройдена. Синтаксис PF принят. Настройки не изменены.'
    echo 'Это проверка совместимости. Блокировка трафика не проверялась.'
}
wizard() {
    local active
    diagnose || return 1
    [[ ! -d $state ]] || fail 'Тест уже запущен или не завершился. Выберите пункт 3.'
    active=$(pfctl -sr) || fail 'Не удалось прочитать состояние PF.'
    if grep -Fq "anchor \"$anchor\"" <<< "$active"; then
        trial
    elif [[ -e $backup ]] || grep -Fq "$anchor" "$conf"; then
        fail 'Группа PF ещё не активна. Перезагрузите Mac. Если это уже сделано, выберите пункт 5 для отката.'
    else
        echo 'Первая подготовка потребует перезагрузки. После неё снова подключите VPN и выберите пункт 2.'
        prepare_anchor prepare
    fi
}
release_guard() {
    [[ -d $state ]] || return 0
    if [[ -f $state/loaded ]]; then
        pfctl -a "$anchor" -F rules || return 1
        rm "$state/loaded"
    fi
    if [[ -s $state/token ]]; then
        pfctl -X "$(cat "$state/token")" || return 1
    fi
    rm -f "$state/token" "$state/rules"
    rmdir "$state"
    echo 'Пробный режим завершён. Прямой выход снова возможен.'
}
probe() {
    local target='https://1.1.1.1/' code
    if [[ $1 == 6 ]]; then target='https://[2606:4700:4700::1111]/'; fi
    code=$(curl -q --noproxy '*' -"$1" -s -I -o /dev/null -w '%{http_code}' --max-time 4 "$target" 2>/dev/null) || return 1
    [[ $code =~ ^[1-5][0-9][0-9]$ ]]
}
wait_step() {
    local remaining=$((deadline - SECONDS - 10)) answer
    (( remaining > 0 )) || return 1
    read -r -t "$remaining" answer || return 1
    [[ $answer == 1 ]]
}
test_connection() {
    local deadline=$((SECONDS + 180)) current
    if ! probe 4; then
        echo 'С VPN нет ответа IPv4. Проверка остановлена, включите WireGuard.'
        return 0
    fi
    echo 'С VPN получен ответ. Отключите WireGuard, затем введите 1 и нажмите Enter. Пустой Enter завершает тест.'
    wait_step || return 0
    current=$(tunnel) || current=''
    if [[ -n $current ]]; then
        echo 'Маршруты всё ещё ведут в туннель. Проверка обрыва не состоялась.'
    elif probe 4 || probe 6; then
        echo 'ПРОВАЛ. При отключённом VPN получен HTTP-ответ. Немедленно подключите VPN.'
    else
        echo 'Оба запроса без VPN остались без HTTP-ответа. Это не исключает других утечек.'
    fi
    echo 'Снова подключите WireGuard, затем введите 1 и нажмите Enter для проверки восстановления.'
    if wait_step; then
        current=$(tunnel) || current=''
        if [[ -f $home/profile ]]; then
            sleep 3
            current=$(profile_iface) || current=''
            nic=$current
        fi
        if [[ -n $current && $current == "$nic" ]] && probe 4; then
            echo 'Связь через VPN восстановлена.'
        else
            echo 'Проверьте VPN. Туннель мог сменить номер или остаться недоступным.'
        fi
    fi
}
trial() {
    local nic endpoint ref token
    nic=$(tunnel) || fail 'Подключите один туннель WireGuard для всего IPv4.'
    echo "Туннель $nic. Введите только IPv4:порт из Endpoint WireGuard, без ключей."
    read -r endpoint
    [[ $endpoint =~ ^[0-9.]+:[0-9]+$ ]] && valid_peer "$endpoint" || fail 'Нужен один неизменный IPv4 и UDP-порт.'
    pfctl -sr | grep -Fq "anchor \"$anchor\"" || fail 'Сначала подключите отдельный anchor по инструкции.'
    local previous
    previous=$(pfctl -a "$anchor" -sr) || fail 'Невозможно проверить anchor.'
    [[ -z $previous ]] || fail 'Уже есть правила. Ничего не изменено.'
    echo 'Тест на 180 секунд. Закройте рабочие приложения. После теста возможен прямой интернет.'
    echo 'TEST — только таймер. GUIDE — мастер с запросами HTTPS к Cloudflare (1.1.1.1 и IPv6).'
    echo 'При сбое защиты Cloudflare может увидеть ваш прямой IP. Запускайте только локально. Enter — отмена.'
    read -r answer
    [[ $answer == TEST || $answer == GUIDE ]] || return 0
    [[ $(tunnel) == "$nic" ]] || fail 'Маршрут изменился.'
    umask 077
    mkdir "$state" || fail 'Сначала выполните off.'
    trap 'release_guard' EXIT
    trap 'exit 1' INT TERM HUP
    rules "$nic" "$endpoint" > "$state/rules"
    pfctl -n -a "$anchor" -f "$state/rules"
    ref=$(pfctl -E 2>&1) || fail 'Не удалось включить PF.'
    token=$(printf '%s\n' "$ref" | awk '/Token/ {print $NF; exit}')
    [[ $token =~ ^[0-9]+$ ]] || fail 'PF не вернул ожидаемый токен. Проверьте состояние PF.'
    echo "$token" > "$state/token"
    touch "$state/loaded"
    pfctl -a "$anchor" -f "$state/rules"
    pfctl -a "$anchor" -sr | grep -q 'block drop out quick' || fail 'Правило блокировки не найдено.'
    echo 'Правила загружены. Проверьте соединение по инструкции. Enter завершит тест досрочно.'
    if [[ $answer == GUIDE ]]; then
        test_connection
    else
        read -r -t 180 unused || true
    fi
}
prepare_anchor() {
    local operation=$1
    if [[ $operation == prepare ]]; then check_rules "$(tunnel)" || fail 'Правила PF не прошли проверку.'; fi
    [[ -f $conf && ! -L $conf ]] || fail 'Ожидался обычный файл pf.conf.'
    if [[ $operation == prepare ]]; then
        [[ ! -e $backup ]] || fail 'Копия уже существует. Проверьте предыдущую подготовку.'
        if grep -Fq "$anchor" "$conf"; then fail 'Точка уже есть в pf.conf.'; fi
        # Only accept a stock-style Apple configuration. Do not mix with custom rules.
        awk '/^[[:space:]]*(#|$)/ {next}
             /^(scrub-anchor|nat-anchor|rdr-anchor|dummynet-anchor|anchor)[[:space:]]+"com[.]apple\/[*]"[[:space:]]*$/ {if($1=="anchor") seen=1; next}
             /^load[[:space:]]+anchor[[:space:]]+"com[.]apple"[[:space:]]+from[[:space:]]+"\/etc\/pf.anchors\/com[.]apple"[[:space:]]*$/ {next}
             {exit 1} END {if(!seen) exit 1}' "$conf" || fail 'Нестандартный pf.conf. Остановлено без изменений.'
        if [[ ${2:-} != confirmed ]]; then
        echo 'Добавить пустой anchor в /etc/pf.conf? Для отмены нажмите Enter. Для продолжения введите PREPARE.'
        read -r answer
        [[ $answer == PREPARE ]] || return 0
        fi
    else
        [[ ! -d $state && -f $backup && ! -L $backup ]] || fail 'Сначала завершите тест. Для восстановления нужна копия.'
        { cat "$backup"; printf '\nanchor "%s"\n' "$anchor"; } | cmp -s - "$conf" || fail 'pf.conf изменился. Автоматическое восстановление отменено.'
        echo 'Вернуть исходный /etc/pf.conf? Для подтверждения введите RESTORE.'
        read -r answer
        [[ $answer == RESTORE ]] || return 0
    fi
    tmp=$(mktemp "${conf}.guard.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    if [[ $operation == prepare ]]; then
        cp -p "$conf" "$tmp"
        printf '\nanchor "%s"\n' "$anchor" >> "$tmp"
        pfctl -nf "$tmp"
        cp -p "$conf" "$backup"
    else
        cp -p "$backup" "$tmp"
        pfctl -nf "$tmp"
    fi
    mv -f "$tmp" "$conf"
    trap - EXIT
    if [[ $operation == restore ]]; then rm "$backup"; fi
    echo 'Для применения изменения перезагрузите Mac. Активные системные правила не перезагружались.'
}
main() {
    [[ $(uname -s) == Darwin ]] || fail 'Только macOS.'
    case "${1:-check}" in
        check) diagnose ;;
        install|uninstall|status|verify|serve)
            [[ $EUID -eq 0 ]] || fail 'Нужны права администратора.'
            case "$1" in
                install) install_live ;;
                uninstall) uninstall_live ;;
                status) status_live ;;
                verify) verify_live ;;
                serve) serve ;;
            esac ;;
        wizard|trial|off|prepare|restore)
            [[ ! -e $home ]] || fail 'Постоянный режим уже установлен. Откройте VPN Guard.command в Программах.'
            [[ $EUID -eq 0 ]] || fail 'Нужны права администратора.'
            case "$1" in
                off) release_guard ;;
                wizard) wizard ;;
                trial) trial ;;
                *) prepare_anchor "$1" ;;
            esac ;;
        *) fail 'check | install | status | verify | uninstall | wizard | prepare | trial | off | restore' ;;
    esac
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
