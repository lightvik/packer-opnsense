#!/bin/sh
# Выполняется в Live-системе. Повторяет пункт «Install (ZFS)» установщика OPNsense
# (/usr/libexec/bsdinstall/opnsense.sh), но без диалогов.
set -eu

export nonInteractive="YES"
export TERM="xterm"
export BSDINSTALL_CHROOT="/mnt"
export BSDINSTALL_TMPETC="/tmp/bsdinstall_etc"
export BSDINSTALL_TMPBOOT="/tmp/bsdinstall_boot"
export BSDINSTALL_LOG="/tmp/bsdinstall_log"
export PATH_FSTAB="${BSDINSTALL_TMPETC}/fstab"
export WORKAROUND_HYBRID=1
export ZFSBOOT_DISKS="vtbd0"
export ZFSBOOT_VDEV_TYPE="stripe"
export ZFSBOOT_CONFIRM_LAYOUT=""
export ZFSBOOT_SWAP_SIZE="${SWAP_SIZE}"

step() { echo "==> $*"; }

run() {
	step "bsdinstall $1"
	# индикатор выполнения рисуется в терминале, в журнале сборки он не нужен
	if ! bsdinstall "$1" > /tmp/step.log 2>&1 < /dev/null; then
		tail -n 40 /tmp/step.log "${BSDINSTALL_LOG}" 2>/dev/null || true
		echo "Ошибка установки на шаге $1" >&2
		exit 1
	fi
}

mkdir -p "${BSDINSTALL_TMPETC}" "${BSDINSTALL_TMPBOOT}"
: > "${PATH_FSTAB}"

run opnsense-zfs
run mount
run opnsense-install
run bootconfig

# Установщик пишет имя диска (vtbd0), а у ВМ с VirtIO SCSI он называется da0, и swap не подключится.
# Метка раздела одинакова на любом диске.
sed -i '' -E 's#^/dev/vtbd0p[0-9]+([[:space:]]+none[[:space:]]+swap)#/dev/gpt/swap0\1#' "${BSDINSTALL_CHROOT}/etc/fstab"

step "Временная конфигурация"
install -m 0640 /tmp/bootstrap-config.xml "${BSDINSTALL_CHROOT}/conf/config.xml"
rm -rf "${BSDINSTALL_CHROOT}/conf/backup" "${BSDINSTALL_CHROOT}/conf/sshd"

run entropy
run umount

step "Перезагрузка в установленную систему"
nohup sh -c 'sleep 2; /sbin/reboot' > /dev/null 2>&1 &
