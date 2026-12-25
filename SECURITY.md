# Security

How this deployment is protected, what the operator must do, and the known gaps.

## Reporting a vulnerability

Do not open a public issue. Contact the repository owner directly with the
details and steps to reproduce.

## Network exposure

| Port | Open to | Purpose |
|---|---|---|
| 443 | Internet | Guacamole |
| 80 | Internet | Redirect to HTTPS |
| 22 | `-AdminCidrs` only | Administration and deployment |
| 3306 | Nobody, or `-MysqlCidrs` only | CLMP database access |
| 8080, 4822 | Not published | Internal to Docker |

guacd has no authentication of its own, so port 4822 must never be published.

Docker bypasses `ufw` for published ports. The network security group is the
firewall for this server.

## Secrets

| Secret | Where it is | In Terraform state |
|---|---|---|
| MySQL and initial `guacadmin` passwords | `.env` on the VM, readable by root only; generated there | No |
| TLS private key | `certs/` on the VM | No |
| SSH private key | Operator's machine | No |
| Service principal secret | Prompted for; held in an environment variable while `deploy.ps1` runs | No |
| Lab VM passwords saved in connections | MySQL, **not encrypted by Guacamole** | No |

Database backups contain the saved lab VM passwords. Protect them like any
other credential.

`.gitignore` excludes `.env`, certificates, keys, `*.tfvars` and Terraform
state. Never force-add them.

## Controls in place

- The default `guacadmin` password is replaced before the database first starts.
- SSH accepts keys only; password sign-in is off.
- nginx allows TLS 1.2 and 1.3 only.
- Guacamole temporarily blocks an address after repeated failed sign-ins.
- nginx does not log `/guacamole/` requests, because their URLs can contain
  session tokens.
- The Guacamole and guacd containers run as non-root users.

## Before going live

- [ ] Create a personal administrator account, then delete or disable `guacadmin`
- [ ] Install a trusted certificate and set Cloudflare to Full (strict)
- [ ] Limit `-AdminCidrs` to fixed addresses, not `0.0.0.0/0`
- [ ] Set up regular database backups and test a restore
- [ ] Give the service principal Contributor on this resource group only
- [ ] Change any password reused from the old manual setup documents or scripts

## Known gaps

- **Two-factor sign-in is off.** See
  [HOWTO.md](HOWTO.md#require-two-factor-sign-in).
- **Cloudflare can be bypassed.** Ports 80 and 443 accept traffic from any
  address, so anyone who knows the VM's address can skip Cloudflare's
  protections. Limiting the `web` rule in `terraform/main.tf` to Cloudflare's
  ranges closes this.
- **Terraform does not verify the VM's SSH host key** when it uploads the app
  and the TLS key.
- **Container images are not updated automatically.** Image tags are not pinned
  by digest, and patches arrive only when the app is redeployed or
  `sudo bash /opt/clmp-guacamole/bootstrap.sh` is run on the VM.
- **There is no central logging or alerting.** Logs stay on the VM.
- **Terraform state is local and unencrypted.** It holds no passwords, but does
  describe the infrastructure.

## If a secret leaks

| Secret | Action |
|---|---|
| Service principal secret | Create a new one in Entra ID and delete the old one |
| `guacadmin` password | [Reset it](HOWTO.md#reset-the-guacadmin-password) |
| TLS key | Reissue the certificate, revoke the old one, and [deploy the new one](HOWTO.md#renew-the-certificate) |
| `guacamole_user` password | Change it in MySQL with `ALTER USER`, update `MYSQL_PASSWORD` in `.env`, then run `sudo docker compose up -d` |
| Database backup | Change every lab VM password stored in it, and all Guacamole passwords |
