#!/bin/bash
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
cd "$(dirname "$0")" || exit 1
echo 'VPN Guard • Mac • тестовая сборка'
echo 'Автоматическая проверка маршрутов и синтаксиса PF без установки'
ok=no
if /bin/bash ./guard.sh check; then ok=yes; fi
echo
echo 'Enter — закрыть без изменений'
if [[ $ok == yes ]]; then echo '2 — мастер пробного запуска WireGuard (нужен администратор)'; fi
echo '3 — снять пробные правила'
echo '5 — восстановить исходный pf.conf'
read -r action
case "$action" in
    2) [[ $ok == yes ]] || exit 1
       sudo /bin/bash ./guard.sh wizard ;;
    3) sudo /bin/bash ./guard.sh off ;;
    5) sudo /bin/bash ./guard.sh restore ;;
    1|'') exit 0 ;;
    *) exit 1 ;;
esac
rc=$?
read -r -p 'Нажмите Enter для выхода. ' unused
exit "$rc"
