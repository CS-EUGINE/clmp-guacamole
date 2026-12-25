output "url" {
  value = "https://${azurerm_public_ip.this.fqdn}/guacamole/"
}

output "public_ip" {
  value = azurerm_public_ip.this.ip_address
}

output "ssh" {
  value = "ssh ${var.admin_username}@${azurerm_public_ip.this.fqdn}"
}

output "admin_password_command" {
  description = "Prints the generated guacadmin password."
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.this.fqdn} sudo grep GUACADMIN_PASSWORD ${local.remote_dir}/.env"
}
