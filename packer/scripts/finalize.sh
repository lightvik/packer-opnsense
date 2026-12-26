#!/bin/sh
# Записывает в образ config.xml пользователя и убирает следы сборки.
# После этого система не загружается: первая загрузка с этой конфигурацией будет на целевом хосте.
set -eu

step() { echo "==> $*"; }

xmllint --noout /tmp/config.xml || { echo "config.xml повреждён" >&2; exit 1; }

step "Конфигурация"
install -m 0640 /tmp/config.xml /conf/config.xml
rm -f /tmp/config.xml /tmp/config.cache

# приводим конфигурацию к версии моделей из образа, как это делает импорт резервной копии
/usr/local/opnsense/mvc/script/run_migrations.php

step "Проверка моделями OPNsense"
/usr/local/opnsense/mvc/script/run_validations.php | tee /tmp/validations.log
if grep -q . /tmp/validations.log; then
	echo "Конфигурация не прошла проверку" >&2
	exit 1
fi

# список плагинов хранится в конфигурации: без него OPNsense покажет их как лишние
for plugin in $(pkg query %n | grep '^os-'); do
	/usr/local/opnsense/scripts/firmware/register.php install "${plugin}"
done

step "Очистка"
pkg clean -ayq
rm -rf /conf/backup /conf/sshd /root/.ssh /root/.history /root/.cache
rm -f /var/db/dhclient.leases.* /var/db/dhcp6c_duid /tmp/validations.log
find /var/log -type f -delete
sync
zpool trim -w zroot
