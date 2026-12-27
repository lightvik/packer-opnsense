# Сборка идёт в два этапа:
#   base: установка с ISO, обновление, плагины. Конфигурация временная (scripts/bootstrap-config.xml).
#   node: копия базового образа, в которую записан config.xml пользователя.
# Поэтому несколько узлов собираются из одного и того же набора пакетов.

locals {
  # Адрес LAN в Live-системе и во временной конфигурации. Сеть существует только внутри QEMU.
  guest_ip = "192.168.1.1"

  firmware_args = var.firmware == "uefi" ? [
    ["-drive", "if=pflash,format=raw,readonly=on,file=${var.ovmf_code}"],
  ] : []

  # Packer заменяет свои аргументы QEMU нашими, поэтому диск и сеть описаны явно.
  # Оболочка root в OPNsense csh, поэтому переменные передаём через env
  execute_command = "env {{ .Vars }} /bin/sh {{ .Path }}"

  # SSH проброшен только на 127.0.0.1: пароль временной конфигурации общеизвестен.
  common_args = concat(local.firmware_args, [
    ["-netdev", "user,id=user.0,net=192.168.1.0/24,host=192.168.1.2,dns=192.168.1.3,dhcpstart=192.168.1.15,hostfwd=tcp:127.0.0.1:{{ .SSHHostPort }}-${local.guest_ip}:22"],
    ["-device", "virtio-net-pci,netdev=user.0"],
    ["-drive", "if=none,id=disk0,file=${var.output_directory}/opnsense.qcow2,format=qcow2,cache=unsafe,discard=unmap,detect-zeroes=unmap"],
    ["-device", "virtio-blk-pci,drive=disk0,bootindex=0"],
  ])
}

source "qemu" "opnsense" {
  qemu_binary      = "/usr/libexec/qemu-kvm" # не лежит в $PATH
  accelerator      = "kvm"
  machine_type     = "q35"
  cpu_model        = "host"
  cpus             = var.cpus
  memory           = var.memory
  headless         = true
  vnc_bind_address = "127.0.0.1"
  vnc_port_min     = 59591
  vnc_port_max     = 59690

  output_directory         = var.output_directory
  vm_name                  = "opnsense.qcow2"
  format                   = "qcow2"
  disk_interface           = "virtio"
  disk_discard             = "unmap"
  disk_compression         = true
  skip_compaction          = false
  use_backing_file         = false
  communicator             = "ssh"
  ssh_username             = "root"
  ssh_password             = "opnsense"
  ssh_timeout              = "20m"
  ssh_file_transfer_method = "sftp"
  boot_wait                = "1s"
  shutdown_command         = "/sbin/shutdown -p now"
  shutdown_timeout         = "5m"
}

build {
  name = "base"

  source "qemu.opnsense" {
    iso_url      = var.iso
    iso_checksum = var.iso_checksum
    disk_size    = var.disk_size

    # Диск пуст, поэтому первая загрузка идёт с ISO, а после установки с диска
    qemuargs = concat(local.common_args, [
      ["-device", "virtio-scsi-pci,id=scsi0"],
      ["-drive", "if=none,id=iso0,media=cdrom,readonly=on,file=${var.iso}"],
      ["-device", "scsi-cd,drive=iso0,bus=scsi0.0,bootindex=1"],
    ])
  }

  provisioner "file" {
    source      = "${path.root}/scripts/bootstrap-config.xml"
    destination = "/tmp/bootstrap-config.xml"
  }

  provisioner "shell" {
    execute_command   = local.execute_command
    script            = "${path.root}/scripts/install.sh"
    environment_vars  = ["SWAP_SIZE=${var.swap_size}"]
    expect_disconnect = true
  }

  provisioner "shell" {
    execute_command   = local.execute_command
    script            = "${path.root}/scripts/update.sh"
    environment_vars  = ["IMAGE_UPDATE=${var.update}", "IMAGE_PLUGINS=${join(" ", var.plugins)}"]
    pause_before      = "15s"
    expect_disconnect = true
  }

  provisioner "shell" {
    execute_command  = local.execute_command
    script           = "${path.root}/scripts/verify.sh"
    environment_vars = ["IMAGE_UPDATE=${var.update}", "IMAGE_PLUGINS=${join(" ", var.plugins)}"]
    pause_before     = "15s"
  }
}

build {
  name = "node"

  source "qemu.opnsense" {
    iso_url      = var.base_image
    iso_checksum = "none"
    disk_image   = true
    disk_size    = var.disk_size
    qemuargs     = local.common_args
  }

  provisioner "file" {
    source      = var.config_xml
    destination = "/tmp/config.xml"
  }

  provisioner "shell" {
    execute_command  = local.execute_command
    script           = "${path.root}/scripts/finalize.sh"
    environment_vars = ["IMAGE_PLUGINS=${join(" ", var.plugins)}"]
  }
}
