#!/bin/bash
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
script=/private/var/db/org.claudereset.vpnguard/guard.sh
echo 'VPN Guard • WireGuard'
echo '1 — состояние (Enter)'
echo '2 — проверить соединение с VPN и без него'
echo '3 — отключить защиту и убрать автозапуск'
read -r action
case "$action" in
    1|'') sudo /bin/bash "$script" status ;;
    2) sudo /bin/bash "$script" verify ;;
    3) sudo /bin/bash "$script" uninstall ;;
    *) exit 1 ;;
esac
read -r -p 'Нажмите Enter для выхода. ' unused
