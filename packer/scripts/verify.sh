#!/bin/sh
# Проверяет базовый образ после перезагрузки в обновлённую систему.
set -eu

fail() { echo "Проверка не пройдена: $*" >&2; exit 1; }

if [ "${IMAGE_UPDATE}" = "true" ]; then
	! opnsense-update -bk -c || fail "ядро или базовая система не обновлены"
	[ "$(pkg query %v opnsense)" = "$(pkg rquery %v opnsense)" ] || fail "пакет opnsense не последней версии"
fi

for plugin in ${IMAGE_PLUGINS}; do
	pkg info -e "${plugin}" || fail "нет плагина ${plugin}"
done

pkg check -d -a -q || fail "нарушены зависимости пакетов"
zpool status -x | grep -q 'all pools are healthy' || fail "пул ZFS повреждён"

echo "==> Базовый образ: $(opnsense-version), FreeBSD $(freebsd-version -ku | sort -u | tr '\n' ' ')"
pkg query '    %n %v' | grep '^    os-' || echo "    плагинов нет"
