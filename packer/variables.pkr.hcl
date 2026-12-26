# Все значения передаёт entrypoint.sh

variable "firmware" {
  type        = string
  description = "Тип прошивки ВМ: bios или uefi"

  validation {
    condition     = contains(["bios", "uefi"], var.firmware)
    error_message = "Допустимо только bios или uefi."
  }
}

variable "iso" {
  type        = string
  default     = ""
  description = "Путь к установочному ISO (только для сборки базового образа)"
}

variable "iso_checksum" {
  type        = string
  default     = "none"
  description = "Контрольная сумма ISO в формате Packer: sha256:<сумма> или none"
}

variable "disk_size" {
  type        = string
  default     = "40G"
  description = "Размер виртуального диска"
}

variable "swap_size" {
  type        = string
  default     = "8g"
  description = "Размер раздела подкачки (как в установщике OPNsense)"
}

variable "update" {
  type        = bool
  default     = true
  description = "Обновить OPNsense до последнего выпуска серии во время сборки"
}

variable "plugins" {
  type        = list(string)
  default     = []
  description = "Плагины, которые войдут в образ, например os-qemu-guest-agent"
}

variable "base_image" {
  type        = string
  default     = ""
  description = "Базовый образ, из которого собирается образ узла"
}

variable "config_xml" {
  type        = string
  default     = "/dev/null"
  description = "config.xml, который войдёт в образ узла"
}

variable "output_directory" {
  type        = string
  description = "Каталог результата, Packer создаёт его сам"
}

variable "cpus" {
  type    = number
  default = 4
}

variable "memory" {
  type    = number
  default = 4096
}

variable "ovmf_code" {
  type        = string
  default     = "/usr/share/edk2/ovmf/OVMF_CODE.fd"
  description = "Прошивка UEFI"
}
