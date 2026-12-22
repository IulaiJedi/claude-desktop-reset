#!/bin/bash
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
cd "$(dirname "$0")" || exit 1
if [[ -f '/Applications/VPN Guard.command' ]]; then
    exec /bin/bash ./Control.command
fi
echo 'VPN Guard • Mac • WireGuard • бета'
echo 'Автоматическая проверка маршрутов и синтаксиса PF без установки'
ok=no
if /bin/bash ./guard.sh check; then ok=yes; fi
echo
echo 'Enter — закрыть без изменений'
if [[ $ok == yes ]]; then echo '1 — установить постоянную защиту (нужен администратор)'; echo '2 — мастер пробного запуска WireGuard (нужен администратор)'; fi
echo '3 — снять пробные правила'
echo '5 — восстановить исходный pf.conf'
read -r action
case "$action" in
    1) [[ $ok == yes ]] || exit 1
       sudo /bin/bash ./guard.sh install ;;
    2) [[ $ok == yes ]] || exit 1
       sudo /bin/bash ./guard.sh wizard ;;
    3) sudo /bin/bash ./guard.sh off ;;
    5) sudo /bin/bash ./guard.sh restore ;;
    '') exit 0 ;;
    *) exit 1 ;;
esac
rc=$?
read -r -p 'Нажмите Enter для выхода. ' unused
exit "$rc"
