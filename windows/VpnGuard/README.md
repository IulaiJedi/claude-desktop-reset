# VPN Guard для AmneziaVPN и WSL2

Экспериментальный модуль. Включается отдельно от Traffic Control и ClaudeReset.
Режим STRICT в Traffic Control ограничивает телеметрию. VPN Guard ограничивает исходящую сеть всех приложений, включая браузер, Claude Code и Codex. HTTP 403 может возникнуть и через VPN.

**До установки** проверьте доступ к локальной консоли. Скопируйте этот каталог на диск Windows, например в C:\VpnGuard. Оставьте открытым PowerShell администратора для отката. Не включайте защиту через удалённую сессию. При смене сети, сервера или адреса туннеля можно остаться без сети. Сервисам Happ, Tailscale и локальной сети может потребоваться отключение защиты.

## Установка

Нужны Windows 11 с включённым брандмауэром, AmneziaVPN с интерфейсом AmneziaVPN (WireGuard, IPv4 /32), Ubuntu-24.04 в WSL2 mirrored с systemd, bash, ip и nft. Поддерживается один сервер с выделенным маршрутом IPv4 /32 через физический шлюз. Запускайте команды в Windows PowerShell от администратора под владельцем WSL.

1. Подключите VPN. Сверьте IP сервера из Check с адресом в конфигурации WireGuard. Уточните UDP-порт сервера. Пример 51820 ниже замените своим портом. Не публикуйте конфигурацию или ключи.
2. Выполните предварительную проверку. Она проверяет nftables с флагом -c и вызывает Windows Firewall в режиме WhatIf. При отсутствии параметров скрипт также выполняет Check.

```powershell
cd C:\VpnGuard
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Guard.ps1 Check -ServerPort 51820
```

3. При совпадении адреса выполните On и введите проверенный адрес сервера. В Windows создаётся группа постоянных правил Teamlead-Amnezia-Guard-v1. В Ubuntu устанавливаются /usr/local/sbin/teamlead-vpn и teamlead-vpn.service. Для защиты только этой Ubuntu добавьте -WslOnly к командам.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Guard.ps1 On -ServerPort 51820
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Guard.ps1 Status
```

## Откат без сети

```powershell
cd C:\VpnGuard
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Guard.ps1 Off
```

Если каталог со скриптами недоступен, в PowerShell администратора можно отдельно снять правила и остановить службу. При первой возможности выполните Off для удаления файлов.

```powershell
Get-NetFirewallRule -Group Teamlead-Amnezia-Guard-v1 | Remove-NetFirewallRule
wsl.exe -d Ubuntu-24.04 -u root -e systemctl disable --now teamlead-vpn.service
wsl.exe -d Ubuntu-24.04 -u root -e nft delete table inet teamlead_vpn
```

## Проверка и границы защиты

Закройте рабочие клиенты перед тестом. С VPN проверьте доступ по имени и IP в обеих системах. Повторите при ручном отключении, аварийном обрыве, после перезапуска WSL и смены Wi-Fi. При отключении оба запроса должны завершиться ошибкой соединения. Любой HTTP-ответ означает, что соединение состоялось. После возврата VPN повторите проверку доступности.

```powershell
curl.exe --noproxy "*" --max-time 5 https://1.1.1.1/
curl.exe --noproxy "*" --max-time 5 https://example.com/
wsl.exe -d Ubuntu-24.04 -e curl --noproxy "*" --max-time 5 https://1.1.1.1/
wsl.exe -d Ubuntu-24.04 -e curl --noproxy "*" --max-time 5 https://example.com/
```

- Windows фильтрует IPv4 по локальному адресу и дополнительно по физическим адаптерам на момент установки. Внешний IPv6 блокируется и с VPN. Есть исключения для loopback, широковещательного IPv4 и сервера VPN (для TCP блок остаётся, для UDP разрешён порт туннеля, прочие протоколы к серверу не фильтруются). Ограничения могут мешать продлению DHCP. После смены конфигурации выполните Off и заново Check и On.
- Ubuntu фильтрует пакеты после маршрутизации и NAT. Разрешены loopback, IPv4 через зеркальный интерфейс с ожидаемым адресом и DNS к локальному резолверу Tailscale 100.100.100.100 через tailscale0. При проблемах с DNS проверьте настройки Tailscale. Служба обновляет имя интерфейса каждые две секунды. При исчезновении маршрута пакет через другой интерфейс блокируется уже установленным правилом.
- Проверены WhatIf в Windows и синтетический обрыв в отдельном сетевом пространстве Ubuntu. Реальное отключение, загрузка ОС, уже открытые соединения и повторное подключение требуют проверки на целевой машине. Нет гарантии защиты до запуска службы, при повторном использовании адреса туннеля, для других дистрибутивов, виртуальных машин или обхода фильтров привилегированным процессом.

Из каталога модуля в Ubuntu изолированный тест запускается командой `sudo unshare --net bash test.sh "$PWD/guard.sh"`. Он создаёт временные интерфейсы только в отдельном сетевом пространстве.
