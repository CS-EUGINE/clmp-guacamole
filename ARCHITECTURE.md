# Architecture

One Azure VM per cluster runs the whole Guacamole stack in Docker Compose.
Terraform creates the VM and installs the stack over SSH.

## Components

```mermaid
flowchart LR
  user[Student or staff browser] -->|HTTPS| cf[Cloudflare]
  cf -->|"443"| nginx
  subgraph vm["Azure VM, Ubuntu 24.04"]
    nginx -->|"8080"| guac["guacamole<br/>web app"]
    guac -->|"4822"| guacd
    guac -->|"3306"| mysql[("mysql")]
    schema["schema<br/>(runs once)"] -.->|init scripts| mysql
  end
  guacd -->|"RDP, SSH, VNC"| labs[Lab VMs]
  clmp[CLMP API] -.->|"3306, optional"| mysql
```

| Service | Image | Role |
|---|---|---|
| `nginx` | `nginx:1.30` | Ends TLS, redirects HTTP to HTTPS, forwards `/guacamole/` including WebSockets |
| `guacamole` | `guacamole/guacamole:1.6.0` | Web app: sign-in, permissions, connection settings |
| `guacd` | `guacamole/guacd:1.6.0` | Opens the RDP, SSH and VNC sessions to lab VMs |
| `mysql` | `mysql:8.4` | Stores users, connections, permissions and history |
| `schema` | `guacamole/guacamole:1.6.0` | Writes the database schema and the generated `guacadmin` password for MySQL's first start, then exits |

## Azure resources

Everything is named after the cluster and created in one resource group.

| Resource | Notes |
|---|---|
| Virtual machine | `Standard_D2s_v5`, 64 GB Standard SSD |
| Virtual network | `10.20.0.0/24`, with one subnet, `10.20.0.0/27` |
| Network security group | 80 and 443 open; 22 limited to `-AdminCidrs`; 3306 closed unless `-MysqlCidrs` is set |
| Public IP | Static, `<cluster-name>.<region>.cloudapp.azure.com` |

## How a deployment works

1. `deploy.ps1` sets the credentials and inputs as environment variables, then
   selects the Terraform workspace named after the cluster.
2. Terraform creates the network and VM. Cloud-init installs Docker.
3. `terraform_data.prepare` waits for cloud-init and creates
   `/opt/clmp-guacamole`.
4. `terraform_data.certificate` uploads the certificate, if one was given.
5. `terraform_data.app` uploads `app/` and runs `bootstrap.sh`, which:
   - generates `.env` with random passwords, on the first run only
   - creates a self-signed certificate if there is none
   - starts the containers and waits up to five minutes for Guacamole to answer

On later runs, steps 4 and 5 repeat only if their inputs changed. Step 5
recreates nginx and Guacamole, which disconnects active sessions.

## Where data lives

| Data | Location | Survives an app update | Survives VM replacement |
|---|---|---|---|
| Users, connections, history | Docker volume `clmp-guacamole_mysql-data` | Yes | **No** |
| Generated passwords | `/opt/clmp-guacamole/.env` | Yes | **No** |
| Certificate and key | `/opt/clmp-guacamole/certs/` | Yes | Uploaded again by Terraform |
| Terraform state | `terraform/terraform.tfstate.d/` on the operator's machine | Yes | Yes |

Changing the admin username or SSH public key replaces the VM. Check the plan
for "must be replaced" before approving it.

## Client addresses

Guacamole blocks addresses after repeated failed sign-ins, so it must see the
visitor's address and not a proxy's. nginx reads it from Cloudflare's
`CF-Connecting-IP` header, trusting that header only from Cloudflare's published
ranges, and passes it on in `X-Forwarded-For`. The ranges are listed in
`app/nginx/default.conf` and need updating if Cloudflare changes them.

## Limits

- Each cluster is a single VM with no failover. A VM outage or restart ends all
  sessions.
- Capacity grows by choosing a larger `vm_size`. Load has not been tested.
- Session recording and shared drives are not configured.
