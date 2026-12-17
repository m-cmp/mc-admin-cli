# M-CMP ADMIN CLI (mcc)
This repository provides a Multi-Cloud ADMIN CLI.    
The name of this tool is mcc(Multi-Cloud admin CLI).    
A sub-system of [M-CMP platform](https://github.com/m-cmp) to deploy and manage Multi-Cloud Infrastructures.    


```
[NOTE]
mcc is currently under development.
So, we do not recommend using the current release in production.
Please note that the functionalities of mcc are not stable and secure yet.
If you have any difficulties in using mcc, please let us know.
(Open an issue or Join the M-CMP Slack)
```

## mcc Overview
- Management tool that supports the installation, execution, status information provision, termination, and API calls of the M-CMP system.
- Currently, infra subcommand is only support docker compose base infra install and management.
  - [infra subcommand](./docs/mc-admin-cli-infra.md)
- If you want to checkout how to run the whole subsystem on the single instance on CSP Instance, see [this document](./docs/running-on-instance.md).
- To enable GCP billing collection in mc-cost-optimizer (BigQuery billing export, OpenBao credentials, GCP setup flow), see [GCP Billing Setup](./docs/cost-optimizer-gcp-billing.md).

## Development & Test Environment
- Go 1.25.0 (minimum required version)
- Docker version 27.3.1
- Docker Compose version v2.29

## Install Docker & Docker Compose V2

- [Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

checkout the commands down below.

```shell
sudo apt-get install -y apt-transport-https ca-certificates curl gnupg-agent software-properties-common

curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo apt-key add -

sudo add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable"

sudo apt-get update

sudo apt-get install -y docker-ce docker-ce-cli docker-compose-plugin
```

Optionally: Grant Docker Permission to Current User. 
- After installation, you may need to allow your current user to access the Docker daemon socket to avoid permission denied errors.

```shell
# Start Docker service
sudo systemctl start docker
sudo systemctl enable docker

# Add current user to the 'docker' group
sudo usermod -aG docker $USER

# Apply changes immediately (no need to log out)
newgrp docker

# Verify Docker access
docker ps
```


## Quick Start (TL;DR)

> For the full step-by-step guide, see the [Quick Guide](#quick-guide) section below.

**1. Configure environment**
```shell
cd mc-admin-cli/conf/docker/conf/mc-iam-manager
cp .env.setup .env
# Edit .env — set required values such as platform admin ID and password
```

**2. Run installAll.sh**
```shell
cd mc-admin-cli/bin
./installAll.sh
```
When prompted for a domain:
- **Dev / Local PC** — press `Enter` (uses default `mciam.local`)
- **Dev / Remote VM** — enter the VM's IP address or domain name
- **Production** — enter your public FQDN (required; DNS A-record must point to this server)

**3. Verify all containers are healthy**
```shell
./mcc infra info
```
Wait until all containers show `healthy`. `mc-iam-manager-post-initial` showing `Exited (0)` is normal.

**4. Open the web console**

Navigate to **`https://<server>:3001`** in your browser.
> ⚠️ Use **https**, not http. When the browser shows a security warning, click **Continue** (or **Advanced → Proceed**).

Default credentials: `mcmp` / `mcmp_password`

---

# Quick Guide
This section describes the minimal process for those who want to set up quickly.   
For more detailed installation guide, please refer to the [Running on Single Instance Guide](https://github.com/m-cmp/mc-admin-cli/blob/main/docs/running-on-instance.md) document.

## Step 1. Clone the Repository

For stable infrastructure deployment, it is recommended to explicitly clone a specific [released version](https://github.com/m-cmp/mc-admin-cli/releases) using the `-b` flag instead of using the latest development version.
```shell
git clone https://github.com/m-cmp/mc-admin-cli.git -b v0.5.0
cd mc-admin-cli/bin
```

For Contributors, clone the latest development branch instead.
```shell
git clone https://github.com/m-cmp/mc-admin-cli.git
cd mc-admin-cli/bin
```

## Step 1-1. Verify mcc Binary (Optional)

Before proceeding, confirm the pre-built binary runs on your system:
```shell
./mcc --version
```

If you see an error like:
```
./mcc: /lib/x86_64-linux-gnu/libc.so.6: version `GLIBC_2.34' not found
```
the pre-built binary requires a newer GLIBC than your OS provides (e.g. Ubuntu 20.04 ships GLIBC 2.31). Rebuild from source as a static binary — see [Build a Static Binary](#build-a-static-binary) below — then return here.

## Step 2. Choose Deployment Mode

Decide which mode fits your environment. `installAll.sh` will prompt you interactively — no manual `.env` editing required.

| | **Mode A — Local / Dev** | **Mode B — Production** |
|---|---|---|
| Domain | Any local name (default: `mciam.local`) | Public FQDN (e.g. `iam.example.com`) |
| TLS Certificate | Self-signed (auto-generated) | Let's Encrypt via certbot |
| DNS | Auto-added to `/etc/hosts` | Public DNS A-record → server IP |
| installAll.sh flag | `--mode dev` | `--mode prod` |
| Browser warning | Certificate warning (acceptable for dev) | No warning (trusted CA) |

**Mode B prerequisite** — DNS A-record for your domain must point to this server's public IP before running `installAll.sh`.

## Step 3. Run installAll.sh

`installAll.sh` automatically:
1. Creates `.env` files from `.env.setup` templates if they do not exist
2. Prompts for Mode (A/B) and domain — or accepts them as CLI flags
3. Asks whether to keep the default credentials still unchanged from `.env.setup` (see below)
4. Injects the domain into the environment files
5. Generates TLS certificates (Mode A: self-signed, Mode B: Let's Encrypt) and nginx config

**Default credentials** — If any target key in `conf/docker/.env` still has its `.env.setup` default, `installAll.sh` asks `Keep all default values?`. Answering `n` prompts for each key (Enter keeps the default; passwords are hidden and confirmed). The default answer is `y` in dev mode and `n` in prod mode. Use `-c y|n` to skip the question; without a terminal, defaults are kept.

Target keys are defined in `conf/docker/.env.setup` — no script change is needed to add or remove one:

| Rule in `.env.setup` | Effect |
|---|---|
| Key name ends with `_PASSWORD` or `_PW` | Always a target |
| `# @ask` on the line above a key | Adds the key (e.g. IDs, names) |
| `# @noask` on the line above a key | Excludes the key, even a password |
| `# @sync=<file>:<KEY>` on the line above a key | Also writes the new value to `<KEY>` in `<file>` (relative to `conf/docker`); for a `.yaml` file, `<KEY>` is a dotted path such as `services.mc-infra-manager.auth.password` |

Keys with an empty default or a `${...}` reference are never targets. New values are written to `conf/docker/.env`, to `conf/docker/conf/mc-iam-manager/.env` when it has the same key, and to any `@sync` target. Databases that are already initialized keep their old credentials, so run `cleanAll.sh` before changing values on an existing setup.

```shell
# Interactive mode — prompts for mode, domain, and run mode
./installAll.sh

# Non-interactive: Mode A — default domain (mciam.local), start in background
./installAll.sh --mode dev --run background

# Non-interactive: Mode A — custom local domain
./installAll.sh --mode dev --domain myhost.local --run background

# Non-interactive: Mode B — real domain, start in background
./installAll.sh --mode prod --domain iam.example.com --run background

# Generate config files only, skip container start
./installAll.sh --mode dev --run skip

# Skip the keep/change question and go straight to per-key credential prompts
./installAll.sh --mode dev --run background --change-defaults y
```

## Step 4. Start the Platform

If you used `--run skip` in Step 3, start all containers now:
```shell
./mcc infra run
```

## Step 5. Verify Startup

Wait a few minutes for all containers to become healthy, then run the checks below.

**(a) Container health — all containers healthy, mc-web-console-api last:**
```shell
./mcc infra info
```
Look for no `unhealthy` entries. `mc-iam-manager-post-initial` will show as `Exited (0)` — that is expected.

**(b) mc-infra-manager readyz:**
```shell
./mcc rest get -u default -p default http://localhost:1323/tumblebug/readyz
```
Expected: `{"message":"CB-Tumblebug is ready","ready":true}`

**(c) Keycloak OIDC discovery (replace `<DOMAIN>` with your `MC_IAM_MANAGER_PUBLIC_DOMAIN`):**
```shell
curl -k https://<DOMAIN>/auth/realms/mciam/.well-known/openid-configuration | grep issuer
```
Expected: `"issuer": "https://<DOMAIN>/auth/realms/mciam"` — must start with `https://` and include `/auth/`.

**(d) mc-iam-manager-post-initial 11-step setup:**

Among other things, these steps seed the platform's menu catalog and role-menu permissions — both chained into a single server-side call, so a single step covers both. The seeds are the bundled copies `conf/docker/conf/mc-web-console/api/conf/webconsole_menu_resources.yaml` (a copy of mc-web-console's canonical catalog) and `conf/docker/conf/mc-iam-manager/permission.yaml`, mounted read-only into the mc-iam-manager container. They are read **once, at first install**: re-running post-init skips the menu step when menus already exist (`skipped: true` in its log), and later menu / role-menu changes are made in the console (Menus, Roles screens) and live in the IAM DB. To overwrite from the yaml again, use the console's Setup Status "Force re-seed ▶ Menu" or `1_setup_manual.sh` option 4b (role mappings are backed up first). When the bundled copies are updated in this repo (new console release), existing installs pick them up only through such a forced re-seed.

```shell
docker logs mc-iam-manager-post-initial | tail -5
```
Expected last lines:
```
=== Automated setup completed successfully ===
[Success] MC-IAM-Manager initialization completed successfully!
```
If the container exited with a non-zero code or the success message is missing, re-run the init script:
```shell
./iam_manager_init.sh
```
Or run individual steps manually using `conf/docker/conf/mc-iam-manager/1_setup_manual.sh`.

**(e) iframe HTTPS proxy endpoints (used by the web console for embedded views):**
```shell
curl -kI https://<DOMAIN>:33002    # Grafana dashboard proxy
curl -kI https://<DOMAIN>:7780     # Cost Optimizer FE proxy
curl -k  https://<DOMAIN>:9090/api/costopti/be/readyz    # Cost Optimizer BE proxy
curl -k  https://<DOMAIN>:9000/actuator/health 2>/dev/null || true  # Cost Optimizer alarm proxy
```
Expected: `:33002` and `:7780` return `HTTP/2 200`; `:9090/readyz` returns `Application is ready`.

## Step 6. Initialize CB-Tumblebug & Access the Web Console

Once `mc-web-console-api` is healthy, initialize CB-Tumblebug using the following instructions:
- [Quick Start Guide – CB-Tumblebug](https://github.com/cloud-barista/cb-tumblebug?tab=readme-ov-file#quick-start-)
- In the guide, running `init.sh` is the required step.

Access the web console with the default credentials:
- **Mode A**: `https://mciam.local:3001` (accept the self-signed certificate warning)
- **Mode B**: `https://<DOMAIN>:3001`
- Username: `mcmp`
- Password: `mcmp_password`

## Step 6-1. Accept the Nexus Community Edition EULA (required for Application Manager)

`mc-application-manager` stores imported packages in Nexus (`mc-application-manager-sonatype-nexus`).
Since Nexus Repository 3.77, the free edition (Community Edition) keeps the Docker registry and other features locked
until an administrator accepts the End User License Agreement. A fresh install starts with `accepted: false`, and
image pushes to the Docker registry fail with `403 You must accept the End User License Agreement`
(e.g. SW Catalogs > Register > Public Registry > Import & Create).

After services start, `installAll.sh` checks the EULA state and skips the question if already accepted.
Otherwise, it asks `[y/N]`; only `y` / `yes` submits approval and verifies the result.
Declining, non-interactive input, or EULA errors do not stop other services or change the installation result;
Nexus uploads/downloads remain restricted until approval. `--run skip` skips this step too.

This requires `python3` and Docker Compose and uses the existing Nexus port and initial administrator password.
To accept later without reinstalling or restarting services:

```shell
cd mc-admin-cli/bin
python3 nexus_eula.py
```

If administrator credentials have changed, set `NEXUS_EULA_PASSWORD` (and optionally `NEXUS_EULA_USERNAME`).

Alternatively, review the EULA (https://links.sonatype.com/products/nxrm/ce-eula), then use the API manually:
```shell
cd mc-admin-cli/conf/docker
NEXUS_PW=$(grep -E '^MC_APPLICATION_MANAGER_NEXUS_INITIAL_PASSWORD=' .env | cut -d= -f2-)
NEXUS_PORT=$(grep -E '^MC_APPLICATION_MANAGER_NEXUS_PORT=' .env | cut -d= -f2-)
EULA_URL="http://localhost:${NEXUS_PORT}/service/rest/v1/system/eula"

# Check the current state (accepted: false on a fresh install)
curl -s -u "admin:${NEXUS_PW}" "$EULA_URL"

# Accept — the request must echo back the disclaimer text returned above
curl -s -u "admin:${NEXUS_PW}" "$EULA_URL" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); d["accepted"]=True; print(json.dumps(d))' \
  | curl -s -o /dev/null -w '%{http_code}\n' -u "admin:${NEXUS_PW}" -X POST \
      -H 'Content-Type: application/json' -d @- "$EULA_URL"
# Expected: 204, and a re-check shows "accepted" : true
```
You can also accept it in the Nexus UI (`http://<host>:${MC_APPLICATION_MANAGER_NEXUS_PORT}`, sign in as `admin`).
The acceptance is stored in the Nexus data volume, so it is required again after `cleanAll.sh` or any reset of
`conf/docker/container-volume/mc-application-manager/nexus`.

## Step 7. Clean Up

If you want to completely reset the environment (removes all Docker containers, images, and volumes):   
**[WARNING] All Docker environments and existing work history on the system will be deleted.**
```shell
cd mc-admin-cli/bin
./cleanAll.sh
```

> **When to run cleanAll.sh**: Always run a full clean before switching deployment modes (dev ↔ prod) or changing the domain. Re-running `installAll.sh` over an existing setup without cleaning first can leave stale certificates, nginx config, or DB state that conflicts with the new configuration.

If you only need to reset containers/volumes but want to avoid re-pulling every image on the next `installAll.sh` run (e.g. to stay under a Docker Hub pull quota), use `--keep-current-images`. This still deletes containers/volumes/networks as usual, keeps the image versions currently pinned in `conf/docker/docker-compose.yaml`, and only removes older versions of those same images:
```shell
./cleanAll.sh --keep-current-images
```

---

## Known Issues

### Cost Optimizer iframe — BE API (in-place workaround required)

The Cost Optimizer frontend JavaScript bundle contains hardcoded URL logic that selects the backend API host at runtime:

| Access method | BE/alarm URL selected | Result |
|---|---|---|
| `localhost` | `http://localhost:9090` | OK (same-origin, no TLS) |
| IP address | `https://{ip}:9090` | OK — IAM nginx HTTPS proxy on :9090 |
| Domain | `https://{domain}:9090` | OK — IAM nginx HTTPS proxy on :9090 |

After every container recreation, apply the following in-place patch to the FE bundle:

```bash
# Find the actual bundle filename first
JS=$(docker exec mc-cost-optimizer-fe ls /usr/share/nginx/html/assets/index-*.js 2>/dev/null | head -1)

docker exec mc-cost-optimizer-fe sh -c "
  # IP branch: http:// → https://
  sed -i 's|t=\`http://\${r}:9090\`,i=\`http://\${r}:9000\`|t=\`https://\${r}:9090\`,i=\`https://\${r}:9000\`|g' $JS
  # Domain branch: no-port https:// → explicit :9090/:9000
  sed -i 's|t=\`https://\${r}\`,i=\`https://\${r}\`|t=\`https://\${r}:9090\`,i=\`https://\${r}:9000\`|g' $JS
"
```

> **Root fix**: The mc-cost-optimizer-fe source code needs to be updated so it always uses `https://{host}:9090` for IP and domain cases. See `todo_mc-cost-optimizer.md` for the development team handoff.

### Cost Optimizer DB schema — keep the init DDL in sync and upgrade existing installations

`conf/docker/conf/mc-cost-optimizer/init/01_init_cost_db_ddl.sql` is a copy of `mysql/init_cost_db_ddl.sql` in [m-cmp/mc-cost-optimizer](https://github.com/m-cmp/mc-cost-optimizer). The first line of the file names the source tag.

- **When you change the `mc-costopti-*` image tags in `docker-compose.yaml`**, replace the init DDL with the file from the same tag. An out-of-date copy makes the cost APIs fail with `Table 'cost.…' doesn't exist`.
- **Existing installations** do not pick up a new init DDL: MariaDB runs `/docker-entrypoint-initdb.d` only on an empty data directory. Apply the upgrade script for the target version from `conf/docker/conf/mc-cost-optimizer/upgrade/` instead. The scripts are idempotent, keep existing rows, and use the root password that the container received from `MC_COST_OPTIMIZER_MYSQL_ROOT_PASSWORD` in `.env`:

```bash
cd conf/docker
# 1. Back up the cost DB
docker exec mc-cost-optimizer-db sh -c 'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --databases cost' > cost-db-backup.sql
# 2. Apply the upgrade (safe to run again)
docker exec -i mc-cost-optimizer-db sh -c 'mariadb -uroot -p"$MYSQL_ROOT_PASSWORD"' < conf/mc-cost-optimizer/upgrade/0.7.0.sql
```

`upgrade/0.7.0.sql` brings a cost DB created from an older init DDL to the v0.7.0 schema (4 missing tables, `gcp_billing_raw` K8s columns, `servicegroup_meta` primary key and `csp_instanceid varchar(300)`, and other column and index differences). No restart is needed. If it stops with `servicegroup_meta has duplicate (csp_type, csp_instanceid) rows`, list them with the query in the script, keep one row per `(csp_type, csp_instanceid)`, and run it again.

`upgrade/1.0.0.sql` is applied on top of the 0.7.0 schema when you move to the 1.0.0 images. It only widens columns (`alarm_history.note` to 300, `product_instancetypefamily` to 100 in `cur_origin` and `tbl_table_billing_detail_202409`) and changes no rows. A DB created from an init DDL older than 0.7.0 applies `0.7.0.sql` first, then `1.0.0.sql`; use the same command with `upgrade/1.0.0.sql`.

### HSTS Cache — switching between dev and prod on the same domain

When you switch from Mode A (self-signed cert) to Mode B (Let's Encrypt) using the same domain, the browser's HSTS cache may block the connection during the transition.

**Workaround**:
1. Use an incognito/private window for the first access after switching, **or**
2. Clear the HSTS cache manually:
   - **Chrome/Edge**: navigate to `chrome://net-internals/#hsts` → "Delete domain security policies" → enter your domain → Delete
   - **Firefox**: use a new browser profile or delete `SiteSecurityServiceState.txt` from your profile folder


### Web Console 504 on long infra operations (nginx read timeout)

Some infra operations are synchronous in mc-infra-manager (CB-Tumblebug): the response comes back only after the CSP finishes. Measured on stage: GCP node delete 62 seconds, AWS EKS NodeGroup create 99 seconds. If that is longer than the nginx `proxy_read_timeout` of the Web Console location, the browser gets **504** (and a failure toast) even though the operation completes successfully afterwards.

The Web Console location (`:3001`) in `conf/docker/conf/mc-iam-manager/nginx.template.conf` (and `nginx.template.local.conf`) uses `proxy_read_timeout 120s` (default was 60s).

**If 504 still occurs**, raise it further. Keep it as short as practical — a longer value only makes the browser wait longer.

```bash
# 1. Edit the Web Console location in the template
#    proxy_read_timeout 120s;  →  e.g. proxy_read_timeout 180s;
vi conf/docker/conf/mc-iam-manager/nginx.template.conf

# 2. Apply to a running installation (generated file)
#    Write the edited copy back with `cat >` so the file keeps its inode (see note below)
NGINX_CONF=conf/docker/container-volume/mc-iam-manager/nginx/nginx.conf
sed '/upstream_console/,/^        }/ s/proxy_read_timeout 120s;/proxy_read_timeout 180s;/' \
  "$NGINX_CONF" > /tmp/nginx.conf.new
cat /tmp/nginx.conf.new > "$NGINX_CONF" && rm /tmp/nginx.conf.new
docker exec mc-iam-manager-nginx nginx -t && docker exec mc-iam-manager-nginx nginx -s reload

# 3. Check the value nginx is actually using
docker exec mc-iam-manager-nginx nginx -T 2>/dev/null | grep proxy_read_timeout
```

> **Note:** `nginx.conf` is bind-mounted into the container as a single file (`/etc/nginx/nginx.conf`). `sed -i` (and editors that save by replacing the file) creates a new file with a new inode, so the container keeps seeing the old content and `nginx -s reload` has no effect. If you already edited it that way, run `docker restart mc-iam-manager-nginx` instead of reload.

To confirm the cause, look for `upstream timed out ... while reading response header from upstream` in `docker logs mc-iam-manager-nginx` at the time of the 504.

## TLS Certificate Auto-Renewal (Mode B)

Let's Encrypt certificates are valid for 90 days. The certificate is stored in the container volume `conf/docker/container-volume/mc-iam-manager/certs` (mounted into `mc-iam-manager-nginx`), **not** in the host's `/etc/letsencrypt`, so a host certbot or `certbot.timer` does not renew it.

`conf/docker/scripts/renew-cert.sh` renews it with the certbot container:
- `mc-iam-manager-nginx` running → **webroot** (nginx keeps serving `/.well-known/acme-challenge/`, no downtime), then `nginx -s reload`
- `mc-iam-manager-nginx` not running → **standalone** (certbot binds port 80)

Port 80 must be reachable from the internet for the HTTP-01 challenge.

### Automatic renewal (cron)

`installAll.sh -m prod` registers `/etc/cron.d/mcmp-cert-renew` (twice daily; certbot renews only within 30 days of expiry). Log: `/var/log/mcmp-cert-renew.log`.

For installations made before this was added, register it once:

```shell
sudo conf/docker/scripts/renew-cert.sh --install-cron
```

### Manual renewal / verification

```shell
sudo conf/docker/scripts/renew-cert.sh --dry-run        # Expected: "all simulated renewals succeeded"
sudo conf/docker/scripts/renew-cert.sh --force-renewal  # renew now (e.g. certificate already expired)
```

Check the served certificate:

```shell
echo | openssl s_client -connect <your-domain>:443 -servername <your-domain> 2>/dev/null | openssl x509 -noout -dates
```

> If you previously installed `certbot-deploy-hook.sh` or a host `certbot` for this domain, remove them — they do not touch the certificate nginx uses.

---

## Firewall Port Information

The following ports should be registered in the firewall if needed:

### **MC-INFRA-CONNECTOR**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-infra-connector | 1024 | TCP | CB-Spider API |

### **MC-INFRA-MANAGER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-infra-manager | 1323 | TCP | CB-Tumblebug API |
| mc-infra-manager-etcd | 2379, 2380 | TCP | etcd cluster |
| mc-infra-manager-postgres | 6432 | TCP | PostgreSQL DB |
| mc-infra-manager-openbao | 8200 | TCP | OpenBao (Vault fork, secret storage) |

### **MC-IAM-MANAGER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-iam-manager | 5000 | TCP | IAM Manager API |
| mc-iam-manager-db | 5432 | TCP | PostgreSQL DB |
| mc-iam-manager-kc | 8080 | TCP | Keycloak |
| mc-iam-manager-nginx | 80, 443 | TCP | Nginx (HTTP redirect + HTTPS) |
| mc-iam-manager-nginx | 3001 | TCP | Web Console Frontend (HTTPS proxy) |
| mc-iam-manager-nginx | 33002 | TCP | Grafana (iframe-safe HTTPS reverse proxy) |
| mc-iam-manager-nginx | 7780 | TCP | Cost Optimizer FE (iframe-safe HTTPS reverse proxy) |

### **MC-COST-OPTIMIZER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-cost-optimizer-fe | 7780 | TCP | Cost Optimizer Frontend (internal, accessed via :7780 HTTPS proxy) |
| mc-cost-optimizer-be | 9090 | TCP | Cost Optimizer Backend (internal, accessed via IAM nginx :9090 HTTPS proxy) |
| mc-cost-optimizer-cost-collector | 8881 | TCP | Cost Collector |
| mc-cost-optimizer-cost-processor | 18082 | TCP | Cost Processor |
| mc-cost-optimizer-cost-selector | 8083 | TCP | Cost Selector |
| mc-cost-optimizer-alarm-service | 9000 | TCP | Alarm Service (internal, accessed via IAM nginx :9000 HTTPS proxy) |
| mc-cost-optimizer-asset-collector | 8091 | TCP | Asset Collector |
| mc-cost-optimizer-cost-azure-collector | 18093 | TCP | Azure Cost Collector |
| mc-cost-optimizer-cost-ncp-collector | 18094 | TCP | NCP Cost Collector |
| mc-cost-optimizer-gcp-collector | 28095 | TCP | GCP Billing Collector ([setup guide](./docs/cost-optimizer-gcp-billing.md)) |
| mc-cost-optimizer-db | 3307 | TCP | MariaDB |

### **MC-APPLICATION-MANAGER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-application-manager-jenkins | 9800 | TCP | Jenkins |
| mc-application-manager-sonatype-nexus | 8081, 5500 | TCP | Nexus Repository |
| mc-application-manager | 18084 | TCP | Application Manager API |

### **MC-WORKFLOW-MANAGER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-workflow-manager-jenkins | 9880 | TCP | Jenkins |
| mc-workflow-manager | 18083 | TCP | Workflow Manager API |

### **MC-DATA-MANAGER**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-data-manager | 3300 | TCP | Data Manager API |

### **MC-WEB-CONSOLE**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-web-console-db | 15432 | TCP | PostgreSQL DB |
| mc-web-console-api | 3000 | TCP | Web Console API |
| mc-web-console-front | 3001 | TCP | Web Console Frontend |

### **MC-OBSERVABILITY**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-observability-manager | 18080 | TCP | Observability Manager |
| mc-observability-infra | 33000 | TCP | Observability Infrastructure |
| mc-observability-rabbitmq | 5672, 1883, 15672 | TCP | RabbitMQ (AMQP, MQTT, Management) |
| mc-observability-maria | 3306 | TCP | MariaDB |
| mc-observability-influx | 8086 | TCP | InfluxDB |
| mc-observability-influx-2 | 8087 | TCP | InfluxDB 2 |
| mc-observability-loki | 3100 | TCP | Loki Log Aggregation |
| mc-observability-tempo | 3200, 4317, 4318 | TCP | Tempo Distributed Tracing |
| mc-observability-grafana | 33001 | TCP | Grafana |
| mc-observability-insight | 9001 | TCP | Observability Insight |
| mc-observability-insight-scheduler | 9002 | TCP | Insight Scheduler |
| mc-observability-mcp-grafana | 8000 | TCP | MCP Grafana Server (LLM-based analysis) |
| mc-observability-mcp-mariadb | 8001 | TCP | MCP MariaDB Server (LLM-based analysis) |
| mc-observability-mcp-influx | 8002 | TCP | MCP InfluxDB Server (LLM-based analysis) |

**Total 49 ports** are configured for external access.

The following ports must be registered in the firewall:
### **Required Firewall Services**
| Service | Port | Protocol | Description |
|---------|------|----------|-------------|
| mc-iam-manager-nginx | 80, 443 | TCP | Nginx entry point (HTTP redirect + HTTPS web console) |
| mc-iam-manager-nginx | 3001 | TCP | Web Console Frontend (HTTPS) |
| mc-iam-manager-nginx | 33002 | TCP | Grafana iframe proxy (HTTPS) |
| mc-iam-manager-nginx | 7780 | TCP | Cost Optimizer FE iframe proxy (HTTPS) |
| mc-iam-manager-nginx | 9090 | TCP | Cost Optimizer BE HTTPS proxy (required for iframe API calls) |
| mc-iam-manager-nginx | 9000 | TCP | Cost Optimizer alarm HTTPS proxy (required for iframe API calls) |
| mc-web-console-api | 3000 | TCP | Web Console API |


---

# Troubleshooting

## `mc-iam-manager` Stays Unhealthy After Install

If `./mcc infra info` shows `mc-iam-manager` as **unhealthy** and
`docker logs mc-iam-manager-post-initial` ends with `ERROR: 1_setup_auto.sh Script execution failed`,
the post-init container started before `mc-iam-manager` finished its first boot.

**Recovery steps:**

```bash
# 1. Confirm all prerequisites are healthy
cd bin && ./mcc infra info

# 2. Remove the exited post-init container, then re-run it (idempotent — safe to repeat)
docker rm mc-iam-manager-post-initial 2>/dev/null
./mcc infra run -s mc-iam-manager-post-initial
docker logs -f mc-iam-manager-post-initial
# Each of the 11 setup steps should finish with ✓

# 3. Verify
curl -s http://localhost:5000/readyz | jq .
# Expected: "status": "healthy"
```

---

# Build from Source

## Build a Static Binary

Use this when the pre-built `bin/mcc` fails with a GLIBC version error (e.g. on Ubuntu 20.04 or other systems with GLIBC < 2.34):

```shell
cd mc-admin-cli/src
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../bin/mcc
```

`CGO_ENABLED=0` produces a fully statically linked binary with no GLIBC dependency. The resulting binary runs on any Linux distribution regardless of the installed GLIBC version.

> **Minimum Go version**: 1.21 or later. Install Go from https://go.dev/dl/ if not already available.

## Platform-Specific Builds (Makefile)

```shell
cd mc-admin-cli/src

# Install / update dependencies
go get -u

# Build for current platform (default: linux amd64)
make

# Cross-compile for other targets
make win        # Windows amd64
make mac        # macOS amd64
make linux-arm  # Linux arm64
make win86      # Windows 386
make mac-arm    # macOS arm64
```

# How to use the mcc

```
mc-admin-cli/bin$ ./mcc -h

The mcc is a tool to operate Cloud-Barista system. 
  
Usage:
  mcc [command]

Available Commands:
  api         Call the M-CMP system's Open APIs as services and actions
  infra       A tool to operate M-CMP system
  help        Help about any command
  rest        rest api call

Flags:
  -h, --help   help for mcc

Use "mcc [command] --help" for more information about a command.
```

For more detailed explanations, see the articles below.   
- [infra sub-command guide](./docs/mc-admin-cli-infra.md)
- [rest sub-command guide](./docs/mc-admin-cli-rest.md)

## docker-compose.yaml
```
The necessary service information for the M-CMP System configuration is defined in the mc-admin-cli/docker-compose-mode-files/docker-compose.yaml file.(By default, it is set to build the desired configuration and data volume in the docker-compose-mode-files folder.)

If you want to change the information for each container you want to deploy, modify the mc-admin-cli/docker-compose-mode-files/docker-compose.yaml file or use the -f option.
```

## infra subcommand
For more information, check out [the infra subcommand document.](./docs/mc-admin-cli-infra.md)


For now, it supports infra's run/stop/info/pull/remove commands.

Use the -h option at the end of the sub-command requiring assistance, or executing 'mcc' without any options will display the help manual.


```
Usage:
  mcc infra [flags]
  mcc infra [command]

Available Commands:
  info        Get information of M-CMP System
  pull        Pull images of M-CMP System containers
  remove      Stop and Remove M-CMP System
  run         Setup and Run M-CMP System
  stop        Stop M-CMP System

Flags:
  -h, --help   help for infra

Use "mcc infra [command] --help" for more information about a command.
```

## infra subcommand examples
Simple usage examples for infra subcommand
```
- ./mcc infra pull [-f ../conf/docker/docker-compose.yaml]
- ./mcc infra run [-f ../conf/docker/docker-compose.yaml]  -d
- ./mcc infra info
- ./mcc infra stop [-f ../conf/docker/docker-compose.yaml]
- ./mcc infra remove [-f ../conf/docker/docker-compose.yaml] -v -i

```
## k8s subcommand
**K8S is not currently supported and will be supported in the near future.**

## rest subcommand
The rest subcommands are developed around the basic features of REST to make it easy to use the open APIs of M-CMP-related frameworks from the CLI.
For now, it supports get/post/delete/put/patch commands.

For more information, check out [the rest subcommand document.](./docs/mc-admin-cli-rest.md)

```
rest api call

Usage:
  mcc rest [flags]
  mcc rest [command]

Available Commands:
  delete      REST API calls with DELETE methods
  get         REST API calls with GET methods
  patch       REST API calls with PATCH methods
  post        REST API calls with POST methods
  put         REST API calls with PUT methods

Flags:
      --authScheme string   sets the auth scheme type in the HTTP request.(Exam. OAuth)(The default auth scheme is Bearer)
      --authToken string    sets the auth token of the 'Authorization' header for all HTTP requests.(The default auth scheme is 'Bearer')
  -d, --data string         Data to send to the server
  -f, --file string         Data to send to the server from file
  -I, --head                Show response headers only
  -H, --header strings      Pass custom header(s) to server
  -h, --help                help for rest
  -p, --password string     Password for basic authentication
  -u, --user string         Username for basic authentication
  -v, --verbose             Show more detail information

Use "mcc rest [command] --help" for more information about a command.
```

## rest command examples
Simple usage examples for rest commands

```
./mcc rest get -u default -p default http://localhost:1323/tumblebug/health
./mcc rest post https://reqres.in/api/users -d '{
                "name": "morpheus",
                "job": "leader"
        }'
```

## api subcommand
For more information, check out [the infra subcommand document.](./docs/mc-admin-cli-api.md)
The api subcommands are developed to make it easy to use the open APIs of M-CMP-related frameworks from the CLI.

```
Call the action of the service defined in api.yaml. 

Usage:
  mcc api [flags]
  mcc api [command]

Available Commands:
  tool        Swagger JSON parsing tool to assist in writing api.yaml files

Flags:
  -a, --action string        Action to perform
  -c, --config string        config file (default "../conf/api.yaml")
  -d, --data string          Data to send to the server
  -f, --file string          Data to send to the server from file
  -h, --help                 help for api
  -l, --list                 Show Service or Action list
  -m, --method string        HTTP Method
  -p, --pathParam string     Variable path info set "key1:value1 key2:value2" for URIs
  -q, --queryString string   Use if you have a query string to add to URIs
  -s, --service string       Service to perform
  -v, --verbose              Show more detail information

Use "mcc api [command] --help" for more information about a command.
```

## api subcommand examples
Simple usage examples for api subcommand.

```
./mcc api --help
./mcc api --list
./mcc api --service spider --list
./mcc api --service spider --action ListCloudOS
./mcc api --service spider --action GetCloudDriver --pathParam driver_name:AWS
./mcc api --service spider --action GetRegionZone --pathParam region_name:ap-northeast-3 --queryString ConnectionName:aws-config01
```
