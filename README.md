<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="logo-dark.svg">
    <img src="logo-light.svg" alt="logo" width="660">
  </picture>
</div>

## Описание

Собирает готовые qcow2-образы OPNsense через Packer и QEMU/KVM:

1. **Базовый образ:** ставит OPNsense с DVD ISO (ZFS), обновляет до последнего выпуска серии, ставит плагины.
2. **Образы узлов:** для каждого `config.xml` делает копию базового образа, записывает в неё конфигурацию и убирает следы сборки.

Несколько узлов получаются с одинаковым набором пакетов. Это важно для пары с HA sync: она требует одинаковой версии.

Установкой управляет SSH, а не нажатия клавиш в консоли, поэтому сборка не зависит от подобранных пауз.

Протестировано с OPNsense **26.7** (ISO), обновление во время сборки до **26.7.11p3**.

## Требования

- Linux-хост с KVM (`/dev/kvm`)
- Docker
- Доступ в интернет во время сборки (не нужен при `UPDATE=false`)
- Около 10 ГБ свободного места

## Быстрый старт

1. Скачать ISO с [зеркала](https://opnsense.org/download/), проверить и распаковать:

   ```bash
   sha256sum OPNsense-26.7-dvd-amd64.iso.bz2   # сравнить с суммой из объявления о выпуске
   bunzip2 OPNsense-26.7-dvd-amd64.iso.bz2
   ```

2. Положить рядом `config.xml`. Его можно создать через
   [opnsense-config-generator](https://github.com/lightvik/opnsense-config-generator).
3. Запустить, передав тип прошивки: `bios` или `uefi`

   ```bash
   docker run \
     --rm \
     --device /dev/kvm \
     --network=host \
     --volume "$(pwd):/workspace" \
     ghcr.io/lightvik/packer-opnsense:latest \
     uefi
   ```

Результат: `output/opnsense.qcow2`.

### Несколько узлов и плагины

```bash
docker run \
  --rm \
  --device /dev/kvm \
  --network=host \
  --volume "$(pwd):/workspace" \
  --env PLUGINS="os-qemu-guest-agent os-bind" \
  ghcr.io/lightvik/packer-opnsense:latest \
  uefi fw01.xml fw02.xml
```

Результат: `output/fw01.qcow2` и `output/fw02.qcow2`.

## Параметры

| Переменная | По умолчанию | Назначение |
|---|---|---|
| `PLUGINS` | пусто | плагины через пробел. Требуют `UPDATE=true`: OPNsense ставит плагины только на последнюю версию |
| `UPDATE` | `true` | обновить OPNsense до последнего выпуска серии |
| `ISO` | самый новый `OPNsense-*-dvd-amd64.iso` | установочный ISO |
| `ISO_SHA256` | пусто | контрольная сумма распакованного ISO. Без неё целостность не проверяется |
| `DISK_SIZE` | `40G` | размер виртуального диска |
| `SWAP_SIZE` | `8g` | раздел подкачки, `0` отключает его |
| `REUSE_BASE` | `false` | не собирать базовый образ заново, взять из `output/base-<прошивка>/` |

`REUSE_BASE=true` экономит время, когда меняется только `config.xml`.

## Что учесть

- **Конфигурация проверяется** моделями OPNsense из самого образа. При ошибке сборка останавливается и показывает, какое поле не подошло.
  Исключение: VLAN, LAGG и Wi-Fi на картах, которых нет на машине сборки (`igb0`, `ix0`). О них сборка
  только предупреждает, имена устройств проверьте сами.
- **Образ содержит секреты** из `config.xml`: не публикуйте его. Базовый образ секретов не содержит, пароль root в нём `opnsense`.
- **Сетевые карты:** если в `config.xml` назначен интерфейс, которого нет у ВМ (например, `vtnet3` при трёх картах),
  при первой загрузке OPNsense попросит назначить интерфейсы в консоли.
- **Обновление зависит от даты сборки:** собранные в разные дни образы могут отличаться версиями.
- **Ключи SSH и сертификат веб-интерфейса** в образ не входят, каждая ВМ создаёт свои при первой загрузке.
- Консоль ВМ во время сборки: VNC `127.0.0.1:59591`, при параллельных сборках следующий свободный порт.

## Файлы

| Файл | Назначение |
|---|---|
| `entrypoint.sh` | точка входа: проверяет параметры, запускает этапы сборки |
| `packer/opnsense.pkr.hcl` | шаблон Packer, этапы `base` и `node` |
| `packer/variables.pkr.hcl` | переменные шаблона |
| `packer/scripts/install.sh` | установка в Live-системе |
| `packer/scripts/update.sh` | обновление и плагины |
| `packer/scripts/verify.sh` | проверка базового образа |
| `packer/scripts/finalize.sh` | запись `config.xml`, проверка, очистка |
| `packer/scripts/bootstrap-config.xml` | временная конфигурация на время сборки |
| `Dockerfile` | образ с Packer, QEMU и OVMF на базе Oracle Linux 10 |

## CI

При push в `master` и в pull request: проверка Dockerfile, shell-скриптов и шаблона Packer.  
При теге `vX.Y.Z`: то же, затем сборка и публикация образа в `ghcr.io/lightvik/packer-opnsense`.
