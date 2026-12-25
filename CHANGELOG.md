# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

Not yet deployed to Azure. The Terraform, Compose and nginx configuration has
been validated, but the running stack has not been tested.

### Added

- Docker Compose stack: Guacamole and guacd 1.6.0, MySQL 8.4 and nginx.
- Terraform deployment to an Azure VM, run through `deploy.ps1`.
- Documentation: how-to guide, architecture, security and decision log.

### Changed from the manual setup

| Before | Now |
|---|---|
| Ubuntu 16.04, Guacamole 1.3.0 compiled on the VM | Ubuntu 24.04, official 1.6.0 images |
| Golden VHD copied, then `ProvisionGuacamole` API called | Terraform builds the VM directly |
| Apache and nginx both installed | nginx only |
| Ports 8080 and 4822 open | Internal to Docker |
| Port 3306 open to everyone | Closed, or limited to `-MysqlCidrs` |
| Shared passwords, default `guacadmin` login | Random passwords per server |
| `chmod 777`, iptables flushed | Not needed |
