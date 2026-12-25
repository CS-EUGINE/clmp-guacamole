# CLMP Guacamole

Apache Guacamole 1.6.0 in Docker, deployed to an Azure VM with Terraform.

```
browser -> Cloudflare -> nginx :443 -> guacamole -> guacd -> lab VMs
                                          |
                                        mysql
```

| Path | Contents |
|---|---|
| `app/` | Docker Compose stack: nginx, Guacamole, guacd, MySQL 8.4 |
| `terraform/` | VM (Ubuntu 24.04), network, firewall, app installation |
| `deploy.ps1` | Runs Terraform with one workspace per cluster |

## Deploy

You need Terraform 1.9+, an RSA SSH key without a passphrase, and either
`az login` or a service principal that can create resources in the group.

```powershell
./deploy.ps1 `
  -SubscriptionId <id> -TenantId <id> -ClientId <id> `
  -ResourceGroupName CS-NWFSC-P -ClusterName csguacprdrndrapp `
  -AdminCidrs <your-public-ip>/32 `
  -CertPath <path>/cert.crt -KeyPath <path>/cert.key
```

- The client secret is prompted for. To use `az login` instead, leave out
  `-TenantId` and `-ClientId`.
- Without `-CertPath` and `-KeyPath`, nginx uses a self-signed certificate.
- Add `-CreateResourceGroup` if the group does not exist. Keep passing it on
  later runs, or Terraform will plan to delete the group.
- Pass the same options on every run. Omitted options return to their defaults.

Terraform prints the URL and a command that shows the generated `guacadmin`
password. Sign in, change it, then create your own admin account.

In Cloudflare, point a proxied record at the VM's DNS name or IP and set
SSL/TLS to **Full**, or **Full (strict)** with a trusted certificate.
**Flexible** causes a redirect loop.

## Update

Edit files in `app/` and run the same `deploy.ps1` command. This restarts
nginx and Guacamole, which disconnects active sessions. The database is kept.

- **Branding or translations:** put extension `.jar` files in `app/extensions/`.
- **Certificate renewal:** rerun with the new files.
- **Guacamole version:** change all three `1.6.0` tags in
  `app/docker-compose.yml`. If the release notes list a schema change, back up
  and apply its upgrade script first.

## Database access

MySQL is closed to the network by default. If the CLMP API writes to the
Guacamole database directly, allow its address with `-MysqlCidrs <ip>/32`. The
database is `guacamole_db`, the user is `guacamole_user`, and the password is
in `/opt/clmp-guacamole/.env` on the VM.

## Back up and restore

The database is on the VM's disk. Replacing or destroying the VM deletes it.

```bash
cd /opt/clmp-guacamole
sudo docker compose exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction guacamole_db' > backup.sql
```

To restore, stop Guacamole, load the file, then start it again:

```bash
sudo docker compose stop guacamole
sudo docker compose exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db' < backup.sql
sudo docker compose start guacamole
```

### Moving from a 1.3.0 server

Dump `guacamole_db` on the old server and restore it as above. Before starting
Guacamole, apply the 1.6.0 schema upgrade:

```bash
sudo docker compose run --rm -T --no-deps --entrypoint cat guacamole \
  /opt/guacamole/extensions/guacamole-auth-jdbc/mysql/schema/upgrade/upgrade-pre-1.6.0.sql |
  sudo docker compose exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db'
```

The restore brings back the old accounts and passwords, including `guacadmin`.

## Troubleshooting

```bash
cd /opt/clmp-guacamole
sudo docker compose ps -a
sudo docker compose logs --tail 100 guacamole guacd
```

## Remove

Run the deploy command with `-Destroy`. This deletes the VM and its database.

## Run locally

In `app/`, copy `.env.example` to `.env`, set the passwords, and put `cert.crt`
and `cert.key` in `certs/`. Then run `docker compose up -d` and open
<https://localhost/guacamole/>.

## Terraform state

State is stored locally in `terraform/terraform.tfstate.d/` and is not
committed. Keep it: Terraform cannot manage a server without it. Use a remote
backend if more than one person deploys.

## Changes from the manual setup

| Before | Now |
|---|---|
| Ubuntu 16.04, Guacamole 1.3.0 compiled on the VM | Ubuntu 24.04, official 1.6.0 images |
| Golden VHD copied, then `ProvisionGuacamole` API called | Terraform builds the VM directly |
| Ports 8080 and 4822 open | Internal to Docker; only 443 and 80 are public |
| Port 3306 open to everyone | Closed, or limited to `-MysqlCidrs` |
| Shared passwords, default `guacadmin` login | Random passwords per server |
| `chmod 777`, iptables flushed | Not needed |
