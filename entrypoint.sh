#!/bin/bash
set -euo pipefail

TEMPLATES="${TEMPLATES:-/opt/packer-opnsense}"

log()  { echo "[packer-opnsense] $*"; }
die()  { echo "[packer-opnsense] ERROR: $*" >&2; exit 1; }
step() { echo; echo "==> $*"; }

usage() {
  cat >&2 <<'EOF'
Использование: <bios|uefi> [config.xml ...]

Для каждого <имя>.xml создаётся output/<имя>.qcow2.
Без списка файлов config.xml превращается в output/opnsense.qcow2.

Переменные окружения:
  PLUGINS      плагины сверх списка из config.xml, через пробел
  UPDATE       true (по умолчанию) или false: обновить OPNsense во время сборки
  ISO          установочный ISO (по умолчанию самый новый OPNsense-*-dvd-amd64.iso)
  ISO_SHA256   контрольная сумма ISO
  DISK_SIZE    размер диска, по умолчанию 31G
  SWAP_SIZE    раздел подкачки, по умолчанию 8g
  REUSE_BASE   true: взять готовый базовый образ из прошлой сборки
EOF
  exit 1
}

# Packer по Ctrl+C ждёт штатного выключения ВМ, поэтому завершаем его вместе с QEMU сами
run_packer() {
  packer build -color=false "$@" "$TEMPLATES" &
  local pid=$! rc=0
  trap 'pkill -KILL -P "$pid" 2>/dev/null; kill -KILL "$pid" 2>/dev/null; exit 130' INT TERM
  wait "$pid" || rc=$?
  trap - INT TERM
  return "$rc"
}

find_iso() {
  local found
  found=$(find . -maxdepth 1 -name 'OPNsense-*-dvd-amd64.iso' -printf '%f\n' | sort -V | tail -1)
  [[ -n "$found" ]] || die "ISO не найден: положите OPNsense-*-dvd-amd64.iso в рабочий каталог или задайте ISO"
  echo "$found"
}

# Список плагинов, который хранит сама OPNsense: <system><firmware><plugins>os-bind,os-chrony</plugins>
config_plugins() {
  xmllint --xpath 'string(/opnsense/system/firmware/plugins)' "$1" 2>/dev/null | tr ',' ' ' \
    || die "Не удалось прочитать $1"
}

plugins_hcl() {
  local list="" plugin
  for plugin in $PLUGINS; do
    [[ "$plugin" =~ ^os-[a-z0-9_-]+$ ]] || die "Недопустимое имя плагина: $plugin"
    list+="\"$plugin\","
  done
  echo "[${list%,}]"
}

# ── аргументы ─────────────────────────────────────────────────────────────────

[[ $# -ge 1 ]] || usage
FIRMWARE="${1,,}"
[[ "$FIRMWARE" == "bios" || "$FIRMWARE" == "uefi" ]] || usage
shift

PLUGINS="${PLUGINS:-}"
UPDATE="${UPDATE:-true}"
DISK_SIZE="${DISK_SIZE:-31G}"
SWAP_SIZE="${SWAP_SIZE:-8g}"
REUSE_BASE="${REUSE_BASE:-false}"

[[ "$UPDATE" == "true" || "$UPDATE" == "false" ]] || die "UPDATE: допустимо true или false"

# Все входные данные проверяем до сборки, она долгая
declare -A NODES=()
if [[ $# -eq 0 ]]; then
  [[ -f config.xml ]] || die "config.xml не найден"
  NODES[opnsense]=config.xml
fi
for config in "$@"; do
  [[ -f "$config" ]] || die "Файл не найден: $config"
  name=$(basename "$config" .xml)
  [[ "$name" != "$(basename "$config")" ]] || die "Ожидается файл .xml: $config"
  [[ -z "${NODES[$name]:-}" ]] || die "Имя $name встречается дважды"
  NODES[$name]="$config"
done

# Узлы собираются из одного базового образа, поэтому плагины в нём общие
for name in "${!NODES[@]}"; do
  PLUGINS+=" $(config_plugins "${NODES[$name]}")"
done
PLUGINS=$(tr -s ' ' '\n' <<< "$PLUGINS" | sed '/^$/d' | sort -u | paste -sd ' ')

WORK="$PWD"
BASE_DIR="$WORK/output/base-$FIRMWARE"
BASE_IMAGE="$BASE_DIR/opnsense.qcow2"
PLUGINS_HCL=$(plugins_hcl)

COMMON_VARS=(-var "firmware=$FIRMWARE" -var "disk_size=$DISK_SIZE")

log "Прошивка: ${FIRMWARE^^}, узлы: ${!NODES[*]}"
log "Плагины: ${PLUGINS:-нет}"

# ── базовый образ ─────────────────────────────────────────────────────────────

if [[ "$REUSE_BASE" == "true" && -f "$BASE_IMAGE" ]]; then
  step "Базовый образ взят из прошлой сборки: $BASE_IMAGE"
  log "UPDATE, ISO и SWAP_SIZE к нему не применяются"
else
  [[ -z "$PLUGINS" || "$UPDATE" == "true" ]] \
    || die "Плагины ($PLUGINS) требуют UPDATE=true: OPNsense ставит их только на последнюю версию"
  ISO="${ISO:-$(find_iso)}"
  [[ -f "$ISO" ]] || die "ISO не найден: $ISO"
  ISO=$(realpath "$ISO")
  CHECKSUM=none
  if [[ -n "${ISO_SHA256:-}" ]]; then
    CHECKSUM="sha256:$ISO_SHA256"
  else
    log "ВНИМАНИЕ: ISO_SHA256 не задан, целостность ISO не проверяется"
  fi

  step "Базовый образ из $(basename "$ISO")"
  rm -rf "$BASE_DIR"
  mkdir -p "$WORK/output"
  run_packer -only='base.*' "${COMMON_VARS[@]}" \
    -var "iso=$ISO" -var "iso_checksum=$CHECKSUM" \
    -var "swap_size=$SWAP_SIZE" -var "update=$UPDATE" -var "plugins=$PLUGINS_HCL" \
    -var "output_directory=$BASE_DIR"
fi

# ── образы узлов ──────────────────────────────────────────────────────────────

for name in "${!NODES[@]}"; do
  step "Образ $name из ${NODES[$name]}"
  tmp="$WORK/output/.build-$name"
  rm -rf "$tmp"
  run_packer -only='node.*' "${COMMON_VARS[@]}" \
    -var "base_image=$BASE_IMAGE" -var "config_xml=$(realpath "${NODES[$name]}")" \
    -var "plugins=$PLUGINS_HCL" \
    -var "output_directory=$tmp"
  mv -f "$tmp/opnsense.qcow2" "$WORK/output/$name.qcow2"
  rm -rf "$tmp"
  log "Готово: output/$name.qcow2"
done
