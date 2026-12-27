#!/bin/sh
# Записывает в образ config.xml пользователя и убирает следы сборки.
# После этого система не загружается: первая загрузка с этой конфигурацией будет на целевом хосте.
set -eu

step() { echo "==> $*"; }

xmllint --noout /tmp/config.xml || { echo "config.xml повреждён" >&2; exit 1; }

# раздел плагина, которого нет в образе, OPNsense молча пропустит, и проверка моделями его не увидит
missing=""
for plugin in ${IMAGE_PLUGINS}; do
	pkg info -e "${plugin}" || missing="${missing} ${plugin}"
done
if [ -n "${missing}" ]; then
	echo "В базовом образе нет плагинов:${missing}. Соберите его заново, без REUSE_BASE" >&2
	exit 1
fi

step "Конфигурация"
install -m 0640 /tmp/config.xml /conf/config.xml
rm -f /tmp/config.xml /tmp/config.cache

# приводим конфигурацию к версии моделей из образа, как это делает импорт резервной копии
/usr/local/opnsense/mvc/script/run_migrations.php

step "Проверка моделями OPNsense"
# configd помнит списки шлюзов и устройств до минуты, а они ещё от временной конфигурации
service configd restart
# Есть сообщения, которые не говорят об ошибке в конфигурации пользователя:
# - алиасы __<имя> (сети интерфейсов, списки плагинов) и группы openvpn, enc0, wireguard OPNsense
#   создаёт сама, и сама же считает недопустимыми. У алиасов пользователя вместо имени здесь UUID;
# - сетевых карт целевого хоста на машине сборки нет, поэтому VLAN, LAGG и Wi-Fi ссылаются
#   на незнакомые ей устройства. Эти сообщения показываем, но сборку не останавливаем.
BUILTIN='^OPNsense\\Firewall\\(Alias\.aliases\.alias\.__[a-zA-Z0-9_]+\.name|Group\.ifgroupentry\.(openvpn|enc0|wireguard)\.[a-z]+) => '
HARDWARE='^OPNsense\\Interfaces\\(Vlan\.vlan\.[^ ]+\.if => Option \[.*\] not in list|Lagg\.lagg\.[^ ]+\.(members|primary_member) => |Wlan\.clone\.[^ ]+\.if => )'
/usr/local/opnsense/mvc/script/run_validations.php > /tmp/validations.all
if grep -E "${HARDWARE}" /tmp/validations.all; then
	echo "Проверьте имена устройств выше: на машине сборки таких нет"
fi
grep -vE -e "${BUILTIN}" -e "${HARDWARE}" /tmp/validations.all > /tmp/validations.log || true
if [ -s /tmp/validations.log ]; then
	cat /tmp/validations.log
	echo "Конфигурация не прошла проверку" >&2
	exit 1
fi

# список плагинов хранится в конфигурации: без него OPNsense покажет их как лишние
for plugin in $(pkg query %n | grep '^os-'); do
	/usr/local/opnsense/scripts/firmware/register.php install "${plugin}"
done

step "Настройки загрузчика и консоли"
# loader.conf и ttys создаются из конфигурации, но действуют со следующей загрузки.
# Без этого первая загрузка шла бы с настройками временной конфигурации.
/usr/local/sbin/pluginctl -s login restart

step "Очистка"
pkg clean -ayq
rm -rf /conf/backup /conf/sshd /root/.ssh /root/.history /root/.cache
rm -f /var/db/dhclient.leases.* /var/db/dhcp6c_duid /tmp/validations.*
find /var/log -type f -delete
sync
zpool trim -w zroot
