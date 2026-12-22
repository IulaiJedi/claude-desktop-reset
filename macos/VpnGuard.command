#!/bin/bash
cd "$(dirname "$0")" || exit 1
echo 'VPN Guard • WireGuard на Mac • тестовая сборка'
echo '1 — проверка без изменений (Enter)'
echo '2 — тест на три минуты после подготовки PF'
echo '3 — снять пробные правила'
echo '4 — подготовить пустой anchor PF (изменяет /etc/pf.conf, потребуется перезагрузка)'
echo '5 — убрать подготовку и восстановить pf.conf'
read -r action
case "$action" in
    2) sudo /bin/bash ./guard.sh trial ;;
    3) sudo /bin/bash ./guard.sh off ;;
    4) sudo /bin/bash ./guard.sh prepare ;;
    5) sudo /bin/bash ./guard.sh restore ;;
    1|'') /bin/bash ./guard.sh check ;;
    *) exit 1 ;;
esac
