#!/bin/sh
# Обновляет установленную систему и ставит плагины.
# Переменные с префиксом IMAGE_: имя PLUGINS занято, pkg читает его из окружения как свою настройку.
# Плагины требуют последней версии пакета opnsense, поэтому без обновления их поставить нельзя.
set -eu

step() { echo "==> $*"; }

retry() {
	for try in 1 2 3; do
		"$@" && return 0
		echo "Попытка ${try} не удалась: $*" >&2
		sleep 10
	done
	return 1
}

step "Установлено: $(opnsense-version)"

if [ "${IMAGE_UPDATE}" = "true" ]; then
	step "Обновление пакетов"
	retry opnsense-update -pt opnsense
elif [ -n "${IMAGE_PLUGINS}" ]; then
	echo "Плагины можно поставить только вместе с обновлением" >&2
	exit 1
fi

for plugin in ${IMAGE_PLUGINS}; do
	step "Плагин ${plugin}"
	retry pkg install -y "${plugin}"
done

if [ "${IMAGE_UPDATE}" = "true" ]; then
	step "Обновление ядра и базовой системы"
	if opnsense-update -bk -c; then
		retry opnsense-update -bk
	fi
fi

step "Перезагрузка"
nohup sh -c 'sleep 2; /usr/local/etc/rc.reboot' > /dev/null 2>&1 &
