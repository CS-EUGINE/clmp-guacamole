# How to

Commands marked **VM** run on the server, from the app directory:

```bash
ssh cloudswyft@<cluster-name>.<region>.cloudapp.azure.com
cd /opt/clmp-guacamole
```

- [Deploy a server](#deploy-a-server)
- [Sign in for the first time](#sign-in-for-the-first-time)
- [Add a lab VM connection](#add-a-lab-vm-connection)
- [Set up Cloudflare](#set-up-cloudflare)
- [Update the app](#update-the-app)
- [Renew the certificate](#renew-the-certificate)
- [Allow another address to SSH](#allow-another-address-to-ssh)
- [Give CLMP access to the database](#give-clmp-access-to-the-database)
- [Require two-factor sign-in](#require-two-factor-sign-in)
- [Back up and restore](#back-up-and-restore)
- [Move data from a 1.3.0 server](#move-data-from-a-130-server)
- [Reset the guacadmin password](#reset-the-guacadmin-password)
- [Upgrade Guacamole](#upgrade-guacamole)
- [Run it locally](#run-it-locally)
- [Remove a server](#remove-a-server)
- [Troubleshoot](#troubleshoot)

## Deploy a server

1. Install Terraform 1.9 or later.
2. Create an SSH key if you don't have one. Leave the passphrase empty:
   `ssh-keygen -t rsa -b 4096`
3. Run the command in the [README](README.md#quick-start), check the plan, and
   type `yes`.

| Option | Use |
|---|---|
| `-ClusterName` | Names the VM and its DNS label. Must be unused in the region |
| `-AdminCidrs` | Addresses allowed to SSH. Must include yours |
| `-Location` | Azure region. Default `Australia East` |
| `-TenantId`, `-ClientId` | Service principal. Leave out to use `az login` |
| `-CertPath`, `-KeyPath` | Certificate and key. Without them nginx uses a self-signed one |
| `-MysqlCidrs` | Addresses allowed to reach MySQL. Closed by default |
| `-CreateResourceGroup` | Create the group if it does not exist |
| `-SshPrivateKeyPath` | Default `~/.ssh/id_rsa`. The public key must be beside it, ending in `.pub` |

**Pass the same options on every later run.** An omitted option returns to its
default. In particular, omitting `-CreateResourceGroup` after using it makes
Terraform plan to delete the group.

## Sign in for the first time

1. Run the `admin_password_command` that Terraform printed.
2. Open the printed URL and sign in as `guacadmin`.
3. Under **Settings > Users**, create your own administrator account.
4. Sign in with that account, then delete or disable `guacadmin`.

## Add a lab VM connection

1. Go to **Settings > Connections > New Connection**.
2. Choose the protocol, usually RDP on port 3389 or SSH on port 22.
3. Enter the lab VM's address and sign-in details.
4. For RDP to a VM with a self-signed certificate, tick **Ignore server
   certificate**.

The lab VM's firewall must allow the Guacamole server's public IP, or its
private IP if the networks are peered. The server's subnet is `10.20.0.0/27`.

## Set up Cloudflare

1. Add a proxied record that points to the VM's DNS name (CNAME) or IP (A).
2. Set SSL/TLS to **Full**, or **Full (strict)** with a trusted certificate.
   **Flexible** causes a redirect loop.

## Update the app

Edit the files in `app/` and rerun your deploy command. This disconnects active
sessions; the database is kept.

For branding or translations, put extension `.jar` files in `app/extensions/`.

## Renew the certificate

Rerun your deploy command with the new `-CertPath` and `-KeyPath`. Include any
intermediate certificates in the `.crt` file, after the server's own.

## Allow another address to SSH

Rerun with every address you want to allow:
`-AdminCidrs 203.0.113.10/32,198.51.100.7/32`

## Give CLMP access to the database

Rerun with `-MysqlCidrs <clmp-ip>/32`, then connect with:

| Setting | Value |
|---|---|
| Host, port | The VM's DNS name, `3306` |
| Database | `guacamole_db` |
| User | `guacamole_user` |
| Password | `MYSQL_PASSWORD` in `/opt/clmp-guacamole/.env` |

Require TLS in the client. Old MySQL clients may need an update to support
MySQL 8.4's `caching_sha2_password` sign-in.

## Require two-factor sign-in

Add this to the `guacamole` service's `environment` in
`app/docker-compose.yml`, then rerun your deploy command:

```yaml
      TOTP_ENABLED: "true"
```

Each user enrols an authenticator app at their next sign-in. If CLMP signs users
in automatically, test that first, because it cannot enter a code.

## Back up and restore

The database is on the VM's disk, and nothing backs it up automatically.

**VM**, back up:

```bash
sudo docker compose exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction guacamole_db' > ~/backup.sql
```

Copy the file off the server. It contains saved connection passwords, so store
it securely.

**VM**, restore. This overwrites the current data:

```bash
sudo docker compose stop guacamole
sudo docker compose exec -T mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db' < ~/backup.sql
sudo docker compose start guacamole
```

## Move data from a 1.3.0 server

1. On the old server: `mysqldump -u root -p guacamole_db > backup.sql`
2. Copy the file to the new VM's home directory.
3. **VM**, load it and upgrade the schema:

   ```bash
   sudo docker compose stop guacamole
   sudo docker compose exec -T mysql sh -c \
     'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db' < ~/backup.sql
   sudo docker compose run --rm -T --no-deps --entrypoint cat guacamole \
     /opt/guacamole/extensions/guacamole-auth-jdbc/mysql/schema/upgrade/upgrade-pre-1.6.0.sql |
     sudo docker compose exec -T mysql sh -c \
     'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db'
   sudo docker compose start guacamole
   ```

The old accounts and passwords come back, including `guacadmin`. If it still
has the default password, change it immediately.

## Reset the guacadmin password

The password in `.env` only applies when the database is first created. To set
a new one later, open MySQL on the **VM**:

```bash
sudo docker compose exec mysql sh -c \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot guacamole_db'
```

Then run this with your own password:

```sql
SET @salt = RANDOM_BYTES(32);
UPDATE guacamole_user
SET password_salt = @salt,
    password_hash = UNHEX(SHA2(CONCAT('NEW-PASSWORD', HEX(@salt)), 256))
WHERE entity_id = (SELECT entity_id FROM guacamole_entity
                   WHERE name = 'guacadmin' AND type = 'USER');
```

## Upgrade Guacamole

1. Read the release notes for schema changes.
2. Back up the database.
3. Change all three Guacamole version tags in `app/docker-compose.yml`. They
   must match.
4. Rerun your deploy command.
5. If the release has a schema upgrade script, apply it as in
   [the 1.3.0 steps](#move-data-from-a-130-server), using that version's file,
   then restart the `guacamole` service.

## Run it locally

With Docker installed, in `app/`:

1. Copy `.env.example` to `.env` and set the passwords.
2. Put `cert.crt` and `cert.key` in `certs/`.
3. Run `docker compose up -d` and open <https://localhost/guacamole/>.

## Remove a server

Back up first, then add `-Destroy` to your deploy command. This deletes the VM
and its database.

## Troubleshoot

**VM**, start with:

```bash
sudo docker compose ps -a
sudo docker compose logs --tail 100 guacamole guacd mysql nginx
```

| Symptom | Likely cause |
|---|---|
| Terraform cannot connect over SSH | Your public IP is not in `-AdminCidrs`, or the key has a passphrase |
| Terraform says the DNS name is taken | Another server in the region uses that `-ClusterName` |
| Deployment stops partway | Fix the cause and rerun the same command; it continues from there |
| Redirect loop | Cloudflare SSL/TLS is set to Flexible |
| 502 from nginx | Guacamole is still starting or has failed. Check its logs |
| Sign-in fails for everyone at one address | Too many failed attempts blocked the address. Wait five minutes |
| Connection opens, then fails | The lab VM is unreachable or rejected the sign-in. Check the `guacd` logs |
| Old `:8080` address does not load | It is closed. Use `https://<host>/guacamole/` |
