variable "resource_group_name" {
  type = string
}

variable "create_resource_group" {
  description = "Create the resource group instead of using an existing one."
  type        = bool
  default     = false
}

variable "location" {
  type    = string
  default = "Australia East"
}

variable "cluster_name" {
  description = "Prefix for every resource, and the public DNS label. Must be unique in the region."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,48}[a-z0-9]$", var.cluster_name))
    error_message = "Use 3-50 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}

variable "admin_username" {
  type    = string
  default = "cloudswyft"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_rsa.pub"
}

variable "ssh_private_key_path" {
  description = "Matching private key, without a passphrase. Used to upload the app; not stored in state."
  type        = string
  default     = "~/.ssh/id_rsa"
}

variable "admin_cidrs" {
  description = "Addresses allowed to SSH. Must include the machine running Terraform."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0
    error_message = "Terraform needs SSH access to install the app."
  }
}

variable "mysql_cidrs" {
  description = "Addresses allowed to reach MySQL on 3306, e.g. the CLMP API. Empty keeps it closed."
  type        = list(string)
  default     = []
}

variable "tls_cert_path" {
  description = "Certificate for nginx, full chain. Empty uses a self-signed one."
  type        = string
  default     = ""
}

variable "tls_key_path" {
  type    = string
  default = ""

  validation {
    condition     = (var.tls_key_path == "") == (var.tls_cert_path == "")
    error_message = "Set both tls_cert_path and tls_key_path, or neither."
  }
}
