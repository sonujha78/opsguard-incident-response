# OpsGuard: Production Incident Response Lab

A self-built, production-style DevOps lab on one Ubuntu machine, without Kubernetes.
It runs a small orders API, breaks it on purpose, and records how each problem was found and fixed.

## Why this project
Installing tools is easy to claim. Diagnosing failures is harder to show. This lab practises
day-to-day operational problems and keeps the evidence as scripts and runbooks.

## Architecture
```mermaid
flowchart LR
  U[User] --> N[Nginx]
  N -->|active| B[API blue]
  N -.->|idle| G[API green]
  B & G --> P[(PostgreSQL)]
  B & G --> R[(Redis)]
```

## Observability and automated response
```mermaid
flowchart LR
  A[API blue and green] -->|metrics| Pr[Prometheus]
  NE[Node Exporter] --> Pr
  A -->|traces| T[Tempo]
  C[Container logs] --> Al[Alloy] --> L[Loki]
  Pr & L & T --> Gr[Grafana]
  Pr -->|alerts| AM[Alertmanager] --> Tr[Triage service]
  Tr -->|reads| L
  Tr -->|reads| Pr
  Tr --> Rep[Incident report]
  Tr -->|restarts a down API| A
```
The only automatic fix is restarting a stopped API container, at most once in 5 minutes.
All other alerts produce a report for a person.

## Delivery pipeline
```mermaid
flowchart LR
  Push --> Lint[Ruff] --> Test[Pytest] --> Secrets[Gitleaks] --> Build --> Scan[Trivy] --> Reg[GHCR]
```
Local deploys build from source with `scripts/deploy.sh <version>`: the idle colour is updated,
checked with `/ready`, and only then receives traffic.

## Stack
Python FastAPI, PostgreSQL, Redis, Nginx, Docker Compose, Terraform, Ansible, GitHub Actions,
Gitleaks, Trivy, Prometheus, Alertmanager, Grafana, Loki, Alloy, Tempo, OpenTelemetry, Toxiproxy.

## Build journey, step by step

Built on Ubuntu 26.04 with 12 CPU cores, 14 GB RAM, Docker 29.1.3 and Docker Compose v5.5.1.

### Phase 0: Repository setup

**Why:** Start with a clean structure and make sure secrets can never be committed by accident.

**What was built:**
- MIT-licensed public repository, cloned over HTTPS with GitHub CLI login
- One folder per concern and a `.gitignore` for `.env`, keys, Terraform state, backups and logs

**Commands:**

```bash
gh auth login
git clone https://github.com/sonujha78/opsguard-incident-response.git
git commit -m "chore: initialise project structure"
```

![The repository right after creation](docs/screenshots/01-repository.png)
*The repository right after creation*

### Phase 1: Orders API, database and cache

**Why:** Incidents need a real application with dependencies.

**What was built:**
- FastAPI service with `/health`, `/ready` and `/orders`
- PostgreSQL for data, Redis for a 30 second list cache
- Non-root container, health checks, memory limits, random database password in `.env`

**Commands:**

```bash
docker compose up -d --build --wait
curl -s localhost:8000/ready
```

**Result observed:**

```text
{"status":"ready"}
{"id":1,"item":"laptop","quantity":2}
```

### Phase 2: Nginx and blue-green deployment

**Why:** Release a new version without moving users to it before it is checked.

**What was built:**
- Two API copies behind Nginx
- `scripts/deploy.sh`: update the idle copy, check `/ready`, validate the Nginx config, reload
- A database advisory lock so both copies can start together

**Commands:**

```bash
./scripts/deploy.sh v2
curl -s localhost:8080/health
```

**Result observed:**

```text
{"status":"ok","version":"v1"}
Traffic is now on green (v2)
{"status":"ok","version":"v2"}
```

### Phase 3: Terraform and Ansible

**Why:** Host setup should be repeatable instead of typed by hand.

**What was built:**
- Terraform Docker provider: monitoring network and data volumes
- Ansible: operational tools and a daily database backup cron job at 14:00
- `scripts/backup.sh`: compressed `pg_dump`, owner-only permissions, 7 day retention

**Commands:**

```bash
terraform -chdir=terraform apply
ansible-playbook ansible/playbook.yml --ask-become-pass
```

**Result observed:**

```text
localhost : ok=3  changed=1  unreachable=0  failed=0
Backup saved: backups/orders-2026-12-28-122232.sql.gz
```

### Phase 4: CI pipeline and security scans

**Why:** Stop broken or unsafe code before an image is published.

**What was built:**
- Test job: Ruff, Pytest, Gitleaks over the full history
- Image job: build, Trivy scan (fails on fixable CRITICAL findings), publish to GHCR tagged with the commit SHA
- Trivy pinned to 0.69.3, a version listed as safe after the March 2026 supply chain compromise

**Commands:**

```bash
gh run watch
gh run view <run-id> --log-failed
```

**Problem 1: lint failed.** Ruff reported `I001 Import block is un-sorted` in the test file, caused by a blank line between two imports. It was reproduced locally with the Ruff container and fixed with `--fix`.

**Problem 2: publish was denied.** Login succeeded and layers uploaded, then the registry returned `denied`.

- Checked the default workflow permission (`read`); the job already declared `packages: write`.
- Renamed the image to match the repository and added the source label. The first run still failed.
- Changed the repository setting to read and write, then re-ran the failed job. It passed.
- The exact root cause was **not confirmed**. Later runs also passed.

![Both package names in GHCR, linked to this repository](docs/screenshots/02-ghcr-packages.png)
*Both package names in GHCR, linked to this repository*

![Workflow permission used for the re-run](docs/screenshots/03-workflow-permissions.png)
*Workflow permission used for the re-run*

![Two failed runs, then the first green run](docs/screenshots/04-ci-runs.png)
*Two failed runs, then the first green run*

### Phase 5a: Metrics, dashboards and alerts

**Why:** Without measurements, a failure is only noticed when a user complains.

**What was built:**
- Request count and latency metrics in the API; `/metrics` blocked at Nginx
- Prometheus, Alertmanager, Node Exporter, Grafana
- Alerts: `APIDown`, `HighErrorRate`, `HighLatency`, `DiskSpaceLow`

**Commands:**

```bash
docker compose stop api-blue
sleep 60
curl -s localhost:9090/api/v1/alerts
```

**Result observed:**

```text
"alertname":"APIDown","instance":"api-blue:8000","state":"firing"
```

### Phase 5b: Logs and traces

**Why:** Metrics show that something is wrong; logs and traces help show where.

**What was built:**
- Alloy ships container logs to Loki
- OpenTelemetry sends API, PostgreSQL and Redis spans to Tempo

**Commands:**

```bash
curl -s localhost:3100/loki/api/v1/label/service/values
curl -s 'localhost:3200/api/search?limit=3'
```

**Problem and fix:** The first Loki query listed no `api-blue` or `api-green`. A later check, after sending more requests, showed both. The likely reason is timing, so no change was made.

### What the Grafana graphs show

![API up status for blue and green](docs/screenshots/05-grafana-up.png)
*`up{job="api"}`: a short drop to 0 at about 15:24, then back to 1. This was likely the containers being recreated to apply log rotation. It is not the 504 drill, which ran earlier.*

![Request rate by path](docs/screenshots/06-grafana-request-rate.png)
*`rate(http_requests_total[5m])`: a steady 0.1 requests per second per series, matching a check or scrape every 10 seconds. `/metrics` requests appear as `path="unmatched"` because the mounted metrics app has no route name. This is a small labelling issue still to fix.*

### Phase 6: Alert triage and safe remediation

**Why:** Collect evidence automatically and fix only what is safe to fix.

**What was built:**
- Webhook service that saves logs and error rate into an incident report
- Restarts only a down API container, at most once in 5 minutes
- Runs as a non-root user but uses the Docker socket, which is close to root access

**Commands:**

```bash
docker compose logs triage --tail 5
ls -lh incidents/
```

**Result observed:**

```text
triage-1 | APIDown api-blue restarted api-blue
```

**Problem and fix:** Ruff's local run flagged `BLE001` (catching every exception) in `triage.py`. It was left in place on purpose so a report is still written when Loki or Prometheus is down. CI lints only `app/`.

### Phase 7: Ten incident drills

Each drill lists the symptom, trigger, checks, root cause, fix and prevention. The script for drill NN is `scripts/incident-NN.sh`.

#### Incident 01: 504 Gateway Timeout when the active API is down

**Symptom**
Requests to `/orders` returned HTTP 504.

**Trigger**
`scripts/incident-01.sh` stops the active API container (api-green in this run).

**Checks**
1. `docker compose ps -a` to find stopped containers.
2. `docker compose logs nginx` showed `upstream timed out ... while connecting to upstream`.
3. `docker compose logs triage` to see the automated action.

**Root cause**
The only upstream that Nginx was sending traffic to had been stopped.

**Fix**
The triage service received the `APIDown` alert and restarted the container.
If it does not: `docker compose start api-green` (or `api-blue`), or move traffic with `scripts/deploy.sh`.

**Result**
Service recovered 43 seconds after the container was stopped.

**Prevention (not yet implemented)**
- Let Nginx fail over to the other colour automatically.
- Shorten the alert delay, while watching for false alarms.

**Note**
The triage service restarts a given container at most once in 5 minutes.

#### Incident 02: Disk almost full, and space not freed after deleting a file

**Symptom**
A 100 MB filesystem reached 95% usage.

**Trigger**
`scripts/incident-02.sh` fills a tmpfs inside a throwaway container. The host disk is not touched.

**Checks**
1. `df -h` to find the full filesystem.
2. `du -ah <dir> | sort -rh | head` to find large files.
3. If `df` shows usage but `du` does not, look for deleted files that are still open:
   `ls -l /proc/[0-9]*/fd | grep deleted` (or `lsof +L1`).

**Root cause**
The log file was deleted while a process still held it open, so its blocks were not released.

**Fix**
Stop or restart the process holding the file. Usage dropped from 95% to 0%.

**Prevention**
Rotate logs. The API containers now keep at most 3 files of 10 MB each (`compose.yaml`).

**Limitation**
This drill does not test the `DiskSpaceLow` alert, which watches only the host `/` filesystem.

#### Incident 03: Container keeps restarting

**Symptom**
The container restarted 5 times and then stayed `exited` with exit code 1.

**Trigger**
`scripts/incident-03.sh` starts a throwaway API container with `REDIS_URL=wrong-value`.

**Checks**
1. `docker ps -a` to see the status.
2. `docker inspect -f '{{.State.ExitCode}} {{.RestartCount}}' <name>`.
3. `docker logs <name>` showed `ValueError: Redis URL must specify one of the following schemes`.

**Root cause**
Invalid environment value. The app failed while starting, so every restart failed the same way.

**Fix**
Set a valid value (`redis://cache:6379/0`) and recreate the container.

**Prevention**
Deploy with `scripts/deploy.sh`: traffic moves only after the new container is healthy and ready.

#### Incident 04: Container killed for running out of memory

**Symptom**
The container exited with code 137 and wrote no application logs.

**Trigger**
`scripts/incident-04.sh` starts a throwaway API container with a 30 MB memory limit.

**Checks**
1. `docker inspect -f '{{.State.ExitCode}} {{.State.OOMKilled}}' <name>` returned `137 true`.
2. `docker stats` shows memory use against the limit for running containers.

**Root cause**
The memory limit was too low for the application to start.

**Fix**
Raise the limit (the API services use 256 MB). If usage keeps growing over time, look for a leak.

**Prevention (partly implemented)**
Memory limits are set on the main services. A memory usage alert is not yet configured.

#### Incident 05: Database connections exhausted

**Symptom**
New clients failed with `remaining connection slots are reserved for roles with the SUPERUSER attribute`.

**Trigger**
`scripts/incident-05.sh` connects 12 clients to a throwaway PostgreSQL with `max_connections=10`.

**Checks**
1. Read the error in the client or application logs.
2. `SELECT usename, count(*) FROM pg_stat_activity GROUP BY 1;` showed 7 connections for `app`.

**Root cause**
10 slots, 3 reserved for superusers, so only 7 were usable. 5 of 12 clients were rejected.

**Fix**
Close idle or stuck sessions, and reduce client concurrency.

**Prevention**
Limit the pool size in each app copy (`max_size=10` here) and keep the total of all pools
below `max_connections`. Use PgBouncer if many clients are needed.

#### Incident 06: Slow API because of database network latency

**Symptom**
`/ready` went from about 6 ms to about 1215 ms.

**Trigger**
`scripts/incident-06.sh` puts Toxiproxy between a test API and PostgreSQL and adds 300 ms latency.

**Checks**
1. Measure response time before and during the problem.
2. Open a slow `slow-api` trace in Tempo to see where time is spent.

**Root cause**
Network delay between the API and the database. The delay adds up across several round trips
per request (likely connection check, BEGIN, query, COMMIT).

**Fix**
Removing the latency restored responses to about 5 ms.

**Prevention**
Keep round trips per request low, set timeouts, and alert on p95 latency (`HighLatency`).

**Limitation**
The test API is not scraped by Prometheus, so this drill does not test the `HighLatency` alert.

#### Incident 07: Bad release blocked before receiving traffic

**Symptom**
The new container was healthy, but `/ready` returned HTTP 503.

**Trigger**
`scripts/incident-07.sh` deploys to the idle colour with a wrong Redis host.

**Checks**
1. Output of `scripts/deploy.sh`.
2. `cat nginx/active.inc` to confirm which colour serves traffic.

**Root cause**
Wrong Redis host. `/health` only shows that the process is up; `/ready` also checks dependencies.

**Fix**
No user-facing fix was needed. The idle container was recreated with the correct settings.

**Prevention**
The deploy script switches traffic only after the readiness check passes.

#### Incident 08: Secret committed to Git

**Symptom**
Gitleaks reported `leaks found: 1`.

**Trigger**
`scripts/incident-08.sh` commits a throwaway private key in a temporary local repository.

**Checks**
1. `gitleaks git <repo> --redact` to find the commit and file.

**Root cause**
A private key was committed. Deleting the file in a later commit did not remove it from history,
and the second scan still found it.

**Fix**
1. Rotate or revoke the secret first. Assume it is compromised.
2. Then clean the history (for example with git filter-repo) and tell anyone who has a clone.

**Prevention**
`.gitignore` blocks common key files, and CI runs Gitleaks on every push to main and every pull request.
CI detects a leak after the push, so a pre-commit hook would be a useful addition.

#### Incident 09: Expired TLS certificate

**Symptom**
`curl` failed with `SSL certificate ... certificate has expired`.

**Trigger**
`scripts/incident-09.sh` starts a throwaway Nginx with an already expired self-signed certificate.

**Checks**
1. `openssl x509 -in tls.crt -noout -enddate`
2. `openssl x509 -in tls.crt -noout -checkend 604800` (expires within 7 days?)

**Root cause**
The certificate's end date was in the past.

**Fix**
Issue a new certificate and reload Nginx. The request then returned HTTP 200.

**Prevention (not yet implemented)**
Automate renewal and alert before expiry.

#### Incident 10: Data loss and restore

**Symptom**
Queries failed with `relation "orders" does not exist`.

**Trigger**
`scripts/incident-10.sh` restores a backup into a temporary database and drops the table there.

**Checks**
1. Confirm which database and table are affected.
2. Find the latest backup in `backups/`.

**Root cause**
The table was dropped (deliberately, in the temporary database).

**Fix**
Restore the latest `pg_dump` backup. The row count went back to 1, in about 0.45 s.

**Prevention**
Daily backup by cron (`ansible/playbook.yml`), kept for 7 days. Test restores regularly.

**Limitation**
The data set was one row, so the time says nothing about large databases.
Backups stay on the same machine; a real system needs an off-host copy.

## Problems met along the way

| Problem | What was learned |
|---|---|
| Ruff import order failure | Run the same lint locally before pushing |
| GHCR push `denied` | Read the failed log; record it when the cause is not proven |
| Expected 502, got 504 | A connection timeout and a refused connection look different |
| API logs missing from the first Loki query | Re-check after generating traffic |
| One commit message mentions a README that was not in it (`e387b0d`) | Check `git status` before committing |

## Run it
Needs Ubuntu, Docker with Compose, Terraform and Ansible.
```bash
git clone https://github.com/sonujha78/opsguard-incident-response.git
cd opsguard-incident-response
cp .env.example .env        # set new passwords
sed -i "s/^TRIAGE_USER=.*/TRIAGE_USER=$(id -u):$(getent group docker | cut -d: -f3)/" .env
echo 'set $backend api-blue;' > nginx/active.inc
mkdir -p incidents
terraform -chdir=terraform init && terraform -chdir=terraform apply
ansible-playbook ansible/playbook.yml --ask-become-pass
docker compose up -d --build --wait
curl localhost:8080/health
```
Grafana: http://localhost:3000 (user `admin`). Prometheus: http://localhost:9090.

## Incident drills
| # | Drill | Result observed | Where it ran |
|---|---|---|---|
| [01](runbooks/01-gateway-errors.md) | Active API stopped | HTTP 504, auto-recovery in 43 s | Lab stack |
| [02](runbooks/02-disk-full.md) | Disk full, deleted file still open | 95% to 0% after stopping the holder | Temporary container |
| [03](runbooks/03-crash-loop.md) | Crash loop | Exit 1, 5 restarts, bad Redis URL | Temporary container |
| [04](runbooks/04-oom-killed.md) | Out of memory | Exit 137, OOMKilled | Temporary container |
| [05](runbooks/05-db-connections.md) | Connections exhausted | 5 of 12 clients rejected | Temporary database |
| [06](runbooks/06-slow-api.md) | 300 ms database latency | About 6 ms to 1215 ms | Test API |
| [07](runbooks/07-bad-release.md) | Bad release | Blocked by readiness check | Lab stack |
| [08](runbooks/08-leaked-secret.md) | Leaked key | Found even after file deletion | Temporary repository |
| [09](runbooks/09-expired-certificate.md) | Expired TLS certificate | Renewed, HTTP 200 | Temporary Nginx |
| [10](runbooks/10-data-loss.md) | Table dropped | Restored from backup | Temporary database |

Each drill has a script, `scripts/incident-NN.sh`, with the same number as its runbook.

## Limitations
- One machine: no high availability and no cloud infrastructure.
- No automatic Nginx failover between blue and green.
- The triage service uses the Docker socket, which is close to root access on the host.
- Alloy also reads the Docker socket.
- Backups are stored on the same machine.
- No load testing, secret encryption or AI-based analysis yet.

## License
MIT
