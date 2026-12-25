resource "azurerm_resource_group" "this" {
  count    = var.create_resource_group ? 1 : 0
  name     = var.resource_group_name
  location = var.location
}

data "azurerm_resource_group" "existing" {
  count = var.create_resource_group ? 0 : 1
  name  = var.resource_group_name
}

locals {
  resource_group = var.create_resource_group ? azurerm_resource_group.this[0].name : data.azurerm_resource_group.existing[0].name

  app_dir    = "${path.module}/../app"
  remote_dir = "/opt/clmp-guacamole"
  app_files = concat(
    ["docker-compose.yml", "bootstrap.sh"],
    [for d in ["nginx", "db", "extensions"] : [for f in fileset(local.app_dir, "${d}/**") : f]]...
  )
  app_hash = sha256(join("", [for f in sort(local.app_files) : "${f}${filesha256("${local.app_dir}/${f}")}"]))

  has_cert  = var.tls_cert_path != ""
  cert_hash = local.has_cert ? filesha256(pathexpand(var.tls_cert_path)) : ""
}

resource "azurerm_virtual_network" "this" {
  name                = "${var.cluster_name}-vnet"
  resource_group_name = local.resource_group
  location            = var.location
  address_space       = ["10.20.0.0/24"]
}

resource "azurerm_subnet" "this" {
  name                 = "default"
  resource_group_name  = local.resource_group
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.20.0.0/27"]
}

resource "azurerm_network_security_group" "this" {
  name                = "${var.cluster_name}-nsg"
  resource_group_name = local.resource_group
  location            = var.location

  security_rule {
    name                       = "ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefixes    = var.admin_cidrs
    destination_port_range     = "22"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "web"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefix      = "*"
    destination_port_ranges    = ["80", "443"]
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = length(var.mysql_cidrs) > 0 ? [1] : []
    content {
      name                       = "mysql"
      priority                   = 120
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      source_address_prefixes    = var.mysql_cidrs
      destination_port_range     = "3306"
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_public_ip" "this" {
  name                = "${var.cluster_name}-ip"
  resource_group_name = local.resource_group
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = var.cluster_name
}

resource "azurerm_network_interface" "this" {
  name                = "${var.cluster_name}-nic"
  resource_group_name = local.resource_group
  location            = var.location

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.this.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.this.id
  }
}

resource "azurerm_network_interface_security_group_association" "this" {
  network_interface_id      = azurerm_network_interface.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}

# The database lives on this VM's OS disk: replacing the VM deletes it.
resource "azurerm_linux_virtual_machine" "this" {
  name                  = var.cluster_name
  resource_group_name   = local.resource_group
  location              = var.location
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.this.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = filebase64("${path.module}/cloud-init.yaml")

  lifecycle {
    # Editing cloud-init must not replace a running server.
    ignore_changes = [custom_data]
  }
}

# Waits for Docker and creates the target directories.
resource "terraform_data" "prepare" {
  triggers_replace = [azurerm_linux_virtual_machine.this.id]
  depends_on       = [azurerm_network_interface_security_group_association.this]

  connection {
    host        = azurerm_public_ip.this.ip_address
    user        = var.admin_username
    private_key = file(pathexpand(var.ssh_private_key_path))
    timeout     = "10m"
  }

  provisioner "remote-exec" {
    inline = [
      "set -e",
      "sudo cloud-init status --wait || [ $? -eq 2 ]",
      "sudo docker compose version",
      "sudo mkdir -p ${local.remote_dir}/certs",
      "sudo chown -R ${var.admin_username} ${local.remote_dir}",
      "chmod 700 ${local.remote_dir}/certs",
    ]
  }
}

# Uploaded over SSH so the private key never enters Terraform state.
resource "terraform_data" "certificate" {
  count            = local.has_cert ? 1 : 0
  triggers_replace = [terraform_data.prepare.id, local.cert_hash]

  connection {
    host        = azurerm_public_ip.this.ip_address
    user        = var.admin_username
    private_key = file(pathexpand(var.ssh_private_key_path))
  }

  # Clear first: a generated placeholder is owned by root.
  provisioner "remote-exec" {
    inline = ["sudo rm -f ${local.remote_dir}/certs/cert.crt ${local.remote_dir}/certs/cert.key"]
  }

  provisioner "file" {
    source      = pathexpand(var.tls_cert_path)
    destination = "${local.remote_dir}/certs/cert.crt"
  }

  provisioner "file" {
    source      = pathexpand(var.tls_key_path)
    destination = "${local.remote_dir}/certs/cert.key"
  }
}

# Runs again whenever the app files, certificate or MySQL exposure change.
resource "terraform_data" "app" {
  triggers_replace = [
    terraform_data.prepare.id,
    local.app_hash,
    local.cert_hash,
    length(var.mysql_cidrs) > 0,
  ]
  depends_on = [terraform_data.certificate]

  connection {
    host        = azurerm_public_ip.this.ip_address
    user        = var.admin_username
    private_key = file(pathexpand(var.ssh_private_key_path))
  }

  provisioner "remote-exec" {
    inline = ["cd ${local.remote_dir} && rm -rf nginx db extensions"]
  }

  provisioner "file" {
    source      = "${local.app_dir}/docker-compose.yml"
    destination = "${local.remote_dir}/docker-compose.yml"
  }

  provisioner "file" {
    source      = "${local.app_dir}/bootstrap.sh"
    destination = "${local.remote_dir}/bootstrap.sh"
  }

  provisioner "file" {
    source      = "${local.app_dir}/nginx"
    destination = local.remote_dir
  }

  provisioner "file" {
    source      = "${local.app_dir}/db"
    destination = local.remote_dir
  }

  provisioner "file" {
    source      = "${local.app_dir}/extensions"
    destination = local.remote_dir
  }

  provisioner "remote-exec" {
    inline = [
      "set -e",
      # Containers run as other users and must be able to read these.
      "chmod -R a+rX ${local.remote_dir}/nginx ${local.remote_dir}/db ${local.remote_dir}/extensions",
      "sudo MYSQL_BIND=${length(var.mysql_cidrs) > 0 ? "0.0.0.0" : "127.0.0.1"} bash ${local.remote_dir}/bootstrap.sh",
    ]
  }
}
