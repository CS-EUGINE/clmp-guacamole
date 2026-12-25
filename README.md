# CLMP Guacamole

Browser access to CLMP lab VMs over RDP, SSH and VNC. Runs Apache Guacamole
1.6.0 in Docker on an Azure VM that Terraform creates.

```
browser -> Cloudflare -> nginx :443 -> guacamole -> guacd -> lab VMs
                                          |
                                        mysql
```

## Quick start

You need Terraform 1.9+, an RSA SSH key without a passphrase, and either
`az login` or a service principal that can create resources in the group.

```powershell
./deploy.ps1 `
  -SubscriptionId <id> -TenantId <id> -ClientId <id> `
  -ResourceGroupName CS-NWFSC-P -ClusterName <name> `
  -AdminCidrs <your-public-ip>/32 `
  -CertPath <path>/cert.crt -KeyPath <path>/cert.key
```

The script prompts for the client secret and shows the plan before it changes
anything. It ends by printing the URL and the command that shows the generated
`guacadmin` password. [HOWTO.md](HOWTO.md) covers the options and first sign-in.

## Repository layout

| Path | Contents |
|---|---|
| `app/` | Docker Compose stack: nginx, Guacamole, guacd, MySQL 8.4 |
| `terraform/` | VM (Ubuntu 24.04), network, firewall, app installation |
| `deploy.ps1` | Runs Terraform with one workspace per cluster |

## Documentation

| Document | Read it to |
|---|---|
| [HOWTO.md](HOWTO.md) | Deploy, update, back up, migrate and troubleshoot |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Understand the components and how a deployment works |
| [SECURITY.md](SECURITY.md) | See the protections, known gaps and pre-launch checklist |
| [DECISION_LOG.md](DECISION_LOG.md) | Find out why it is built this way |
| [CHANGELOG.md](CHANGELOG.md) | See what changed, including from the manual setup |
