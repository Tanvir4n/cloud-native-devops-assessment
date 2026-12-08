<p align="center">
  <img src="assets/hero.svg" alt="Cloud-Native DevOps Assessment Animated Hero" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/Tanvir4n/cloud-native-devops-assessment/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/Tanvir4n/cloud-native-devops-assessment/ci.yml?branch=main&label=CI%20Pipeline&style=for-the-badge&logo=githubactions&logoColor=white" alt="CI Pipeline" />
  </a>
  <img src="https://img.shields.io/badge/Node.js-22_Alpine-339933?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Node.js 22" />
  <img src="https://img.shields.io/badge/Docker-Multi--Arch-2496ED?style=for-the-badge&logo=docker&logoColor=white" alt="Docker" />
  <img src="https://img.shields.io/badge/Terraform-AWS_IaC-7B42BC?style=for-the-badge&logo=terraform&logoColor=white" alt="Terraform" />
  <img src="https://img.shields.io/badge/Kubernetes-HPA_%26_Kustomize-326CE5?style=for-the-badge&logo=kubernetes&logoColor=white" alt="Kubernetes" />
  <img src="https://img.shields.io/badge/Observability-Prom_%2B_Grafana_%2B_Loki-F46800?style=for-the-badge&logo=grafana&logoColor=white" alt="Observability" />
</p>

---

# DevOps Engineer Assessment Task

End-to-end implementation of a containerized Node.js web service with CI/CD security gates, Terraform AWS infrastructure, Kubernetes deployment manifests, a full Prometheus/Grafana/Loki/Alloy/Node Exporter/cAdvisor observability stack, and a production-ready Linux health-check script.

---

## Repository Structure

```text
.
├── app/                          # Node.js Express service, unit tests, ESLint config
├── .github/workflows/
│   ├── ci.yml                    # PR checks: ESLint, unit tests + coverage, Hadolint, ShellCheck, Trivy
│   └── cd.yml                    # Main push: OIDC -> multi-arch build -> ECR -> SSM deploy + rollback
├── terraform/                    # AWS EC2, IAM (least privilege), SG, ECR, CloudWatch, S3 backend
│   └── environments/             # staging.tfvars & production.tfvars
├── k8s/                          # Namespace, ConfigMap, Secret template, Deployment, Service, Ingress, HPA
├── observability/
│   ├── prometheus/               # Scrape config & 4 alerting rules
│   ├── loki/                     # Loki config with 7d retention & structured metadata
│   ├── alloy/                    # Docker log discovery & JSON parsing pipeline
│   └── grafana/                  # Provisioned datasources & 3 JSON dashboards
├── scripts/
│   ├── system_health.sh          # Bash health check (--cpu, --mem, --disk, --json, log rotation)
│   ├── systemd/                  # systemd service + 5-minute timer
│   └── cron/                     # Cron entry (every 5 minutes)
├── Dockerfile                    # Multi-stage Alpine build, non-root user, HEALTHCHECK, OCI labels
├── .dockerignore
├── docker-compose.yml            # Local app service (port 8080, healthcheck, resource limits)
├── docker-compose.monitoring.yml # Prometheus, Loki, Alloy, Node Exporter, cAdvisor, Grafana
└── .env.example                  # Environment template for local Compose & Grafana credentials
```

---

## Architecture & Flowcharts

### Figure 1: End-to-End System Architecture

```mermaid
flowchart LR
  subgraph CI_CD["CI/CD & Registry"]
    Commit["Git Commit / PR"] --> CI["GitHub Actions CI<br/>(ESLint, Tests, Hadolint, ShellCheck, Trivy)"]
    CI -->|"Merge to main"| CD["GitHub Actions CD<br/>(Multi-arch Buildx + OIDC)"]
    CD --> ECR["Amazon ECR<br/>(sha-xxx & v1.0.0-xxx)"]
  end

  subgraph AWS["AWS Deployment Target (Terraform)"]
    ECR -->|"Pull via IAM Instance Profile"| EC2["EC2 Instance (AL2023 + Docker)"]
    CD -->|"aws ssm send-command + /health smoke test"| EC2
    EC2 -->|"awslogs driver"| CW["CloudWatch Logs"]
  end

  subgraph K8s["Local Kubernetes (kind / minikube / k3d)"]
    Ingress["Ingress / port-forward"] --> Svc["Service (ClusterIP :80)"]
    Svc --> Pods["Deployment (2..6 Pods via HPA)<br/>Non-root, Read-Only RootFS"]
  end

  subgraph Obs["Local Observability Stack (Docker Compose)"]
    App["App :8080 (/metrics, JSON stdout)"] -->|"scrape /metrics"| Prom["Prometheus (15d)"]
    NE["Node Exporter"] -->|"host metrics"| Prom
    CA["cAdvisor"] -->|"container metrics"| Prom
    App -->|"Docker socket"| Alloy["Grafana Alloy"]
    Alloy -->|"push parsed JSON logs"| Loki["Loki (7d)"]
    Prom --> Graf["Grafana (:3000)"]
    Loki --> Graf
  end
```

### Figure 2: CI/CD Security Gates & Auto-Rollback Flowchart

```mermaid
flowchart TD
  PR["Pull Request to main"] --> Lint["ESLint + Node Unit Tests & Coverage"]
  PR --> InfraLint["Hadolint (Dockerfile) + ShellCheck (scripts/)"]
  Lint --> BuildScan["Docker Buildx + Trivy Vulnerability Scan"]
  InfraLint --> BuildScan
  BuildScan -->|"CRITICAL CVE found"| FailPR["Block Merge (Exit 1)"]
  BuildScan -->|"0 CRITICAL CVEs"| PassPR["PR Checks Pass"]

  PassPR -->|"Merge to main"| OIDC["GitHub OIDC -> Assume AWS IAM Role"]
  OIDC --> MultiArch["Build Multi-Arch (amd64 + arm64) with GHA Cache"]
  MultiArch --> PushECR["Push Immutable Tags (sha-xxx & v1.0.0-xxx) to ECR"]
  PushECR --> SSM["aws ssm send-command -> EC2"]
  SSM --> Smoke{"Smoke Test<br/>GET /health == 200?"}
  Smoke -->|"Yes (within 60s)"| Live["Deployment Healthy"]
  Smoke -->|"No (Timeout / Error)"| Rollback["Auto-Rollback to Previous Image Tag + Fail Pipeline"]
```

### Figure 3: AWS Infrastructure & Least-Privilege IAM Boundary

```mermaid
flowchart TB
  subgraph TFState["Terraform Remote State"]
    S3["S3 Bucket (Encrypted)"]
    DDB["DynamoDB Table (State Lock)"]
  end

  subgraph VPC["Default AWS VPC"]
    SG["Security Group<br/>Ingress: 8080/tcp only (No SSH :22)<br/>Egress: 443/80 for ECR/SSM/CW"]
    EC2["EC2 Instance (AL2023 + IMDSv2 Required)<br/>Encrypted 20GB gp3 EBS"]
    IAM["IAM Instance Profile (Least Privilege)<br/>• ECR Pull (specific repo)<br/>• CloudWatch Logs Write<br/>• AmazonSSMManagedInstanceCore"]
    SG --- EC2
    IAM --- EC2
  end

  ECR["Amazon ECR (Immutable Tags + Scan on Push)"] -->|"docker pull"| EC2
  EC2 -->|"awslogs driver"| CW["CloudWatch Log Group (/devops-app/env)"]
```

### Figure 4: Kubernetes Zero-Downtime Rollout & HPA Topology

```mermaid
flowchart LR
  Client["Client Traffic"] --> Ingress["NGINX Ingress (devops-app.local)"]
  Ingress --> Svc["Service (ClusterIP :80 -> :8080)"]
  Svc --> Pod1["Pod 1 (Non-root 10001, RO RootFS)<br/>Liveness & Readiness: /health"]
  Svc --> Pod2["Pod 2 (Non-root 10001, RO RootFS)<br/>Liveness & Readiness: /health"]
  Svc -.->|"maxSurge: 1, maxUnavailable: 0"| PodN["Pod N (Rolling Update / HPA)"]
  CM["ConfigMap (PORT, LOG_LEVEL, ENV)"] --> Pod1 & Pod2
  Sec["Secret (Runtime Only, Not in Git)"] --> Pod1 & Pod2
  HPA["HPA (min: 2, max: 6 @ 70% CPU)"] -->|"Scales Replicas"| Pod1 & Pod2 & PodN
```

### Figure 5: Observability Data Flow & Incident Investigation

```mermaid
sequenceDiagram
  autonumber
  participant App as Node.js App (:8080)
  participant Prom as Prometheus (15d)
  participant Alloy as Grafana Alloy
  participant Loki as Loki (7d)
  participant Graf as Grafana (:3000)

  loop Every 15s
    Prom->>App: Scrape /metrics (count, errors, latency histogram)
  end
  App->>Alloy: Emit structured JSON logs to stdout
  Alloy->>Alloy: Extract low-cardinality labels (level, method) + metadata (path, status)
  Alloy->>Loki: Push parsed log streams
  Graf->>Prom: Query error rate & p50/p95/p99 latency
  Graf->>Loki: Query {service="app", level=~"warn|error"} | json
  Note over Graf: Error spike & matching JSON logs appear side-by-side
```

### Figure 6: `system_health.sh` Execution & Threshold Decision Flow

```mermaid
flowchart LR
  Start["Run system_health.sh<br/>(--cpu 90 --mem 85 --disk 80)"] --> Collect["Collect CPU, Memory, Disk,<br/>Load Avg & Top 5 Memory Procs"]
  Collect --> Rotate{"Log > 1 MiB?"}
  Rotate -->|"Yes"| DoRotate["Rotate .1 -> .2 -> .3"]
  Rotate -->|"No"| Eval
  DoRotate --> Eval{"Check Thresholds"}
  Eval -->|"All < Warn"| Exit0["Log Entry + Exit 0 (Healthy)"]
  Eval -->|">= Warn & < Crit"| Exit1["Print [WARNING] + Exit 1"]
  Eval -->|">= Crit"| Exit2["Print [CRITICAL] + Exit 2"]
```

---

## Step 1: Running Locally (App & Observability Stack)

### Prerequisites
- Docker & Docker Compose v2 (`docker compose`)
- Node.js 20+ (optional, for running tests directly on host)

### Start the App + Observability Stack
1. Create your local `.env` file from the template and set a strong Grafana password:
   ```bash
   cp .env.example .env
   # Edit .env and set GRAFANA_ADMIN_PASSWORD
   ```
2. Start the application and full monitoring/logging stack:
   ```bash
   docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d --build
   ```
3. Verify the application endpoints:
   ```bash
   curl http://localhost:8080/
   curl http://localhost:8080/health
   curl http://localhost:8080/metrics
   ```
4. Access **Grafana** (the only observability port exposed to the host):
   - URL: `http://localhost:3000`
   - Username/Password: values of `GRAFANA_ADMIN_USER` / `GRAFANA_ADMIN_PASSWORD` in `.env`
   - Dashboards are pre-provisioned under **Dashboards -> DevOps Assessment**:
     - `Application Overview & Logs` (request rate, error rate, p50/p95/p99 latency + Loki logs side-by-side)
     - `Host Metrics (Node Exporter)`
     - `Container Metrics (cAdvisor)`

### Final Image Size
- The multi-stage `Dockerfile` uses `node:22.14.0-alpine3.21` (installing only production dependencies in the `builder` stage and running as non-root UID `10001`), yielding an expected image size of ~135–145 MB (`docker images devops-assessment-app` to verify locally).

---

## Step 2: Running Unit Tests & Linting

```bash
cd app
npm ci
npm run lint
npm run test:coverage
```

### GitHub Actions Secrets & Variables
Configured in **Repository Settings -> Secrets and variables -> Actions**:
- **Secrets**:
  - `AWS_ROLE_ARN`: IAM Role ARN trusted by GitHub OIDC (`token.actions.githubusercontent.com`) with permissions to push to ECR and invoke `ssm:SendCommand` on the target EC2 instance.
- **Variables**:
  - `AWS_REGION`: e.g. `us-east-1`
  - `ECR_REPOSITORY`: e.g. `devops-assessment-staging`
  - `EC2_INSTANCE_ID`: EC2 instance ID output by Terraform (optional; if unset, `deploy-to-ec2` is skipped)
  - `DEPLOY_ENVIRONMENT`: `staging` or `production`

---

## Step 3: Terraform (AWS Infrastructure)

### Prerequisites
- Terraform `>= 1.6.0`
- AWS CLI configured with credentials
- An S3 bucket and DynamoDB table for remote state locking

### Usage
```bash
cd terraform

terraform init \
  -backend-config="bucket=<YOUR_STATE_BUCKET>" \
  -backend-config="key=devops-assessment/staging/terraform.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="dynamodb_table=<YOUR_LOCK_TABLE>"

terraform plan -var-file="environments/staging.tfvars"
terraform apply -var-file="environments/staging.tfvars"
```

To tear down after testing:
```bash
terraform destroy -var-file="environments/staging.tfvars"
```

---

## Step 4: Kubernetes Deployment

### Deploy to a Local Cluster (`kind` / `minikube` / `k3d`)
1. Build and load the local image into your cluster (example for `kind`):
   ```bash
   docker build -t devops-assessment-app:1.0.0 .
   kind load docker-image devops-assessment-app:1.0.0
   ```
2. Create the runtime Secret (never commit plain-text secrets to Git):
   ```bash
   kubectl apply -f k8s/namespace.yaml
   kubectl create secret generic devops-app-secrets \
     --namespace devops-app \
     --from-literal=API_KEY="local-dev-secret" \
     --dry-run=client -o yaml | kubectl apply -f -
   ```
   *(In production, replace manual `kubectl create secret` with **External Secrets Operator** backed by AWS Secrets Manager, or **Sealed Secrets**.)*
3. Apply the Kustomize manifests:
   ```bash
   kubectl apply -k k8s/
   kubectl -n devops-app get pods,svc,hpa
   ```
4. Access the service via Ingress (`devops-app.local` if an NGINX Ingress Controller is installed) or `port-forward`:
   ```bash
   kubectl -n devops-app port-forward svc/devops-app 8080:80
   curl http://localhost:8080/health
   ```

### Zero-Downtime Rolling Update & Rollback
The Deployment uses `maxSurge: 1` and `maxUnavailable: 0` with `readinessProbe` on `/health`, ensuring new pods pass health checks before old pods terminate:
```bash
# Trigger a rolling update to a new image version
kubectl -n devops-app set image deployment/devops-app devops-app=devops-assessment-app:1.1.0
kubectl -n devops-app rollout status deployment/devops-app

# Roll back to the previous revision if issues are detected
kubectl -n devops-app rollout undo deployment/devops-app
kubectl -n devops-app rollout status deployment/devops-app
```

### Adapting for Production on Amazon EKS
- **Ingress Controller**: Replace local NGINX Ingress annotations with **AWS Load Balancer Controller** (`ingressClassName: alb`) provisioning an internet-facing ALB with ACM TLS certificates.
- **Secrets Management**: Use **External Secrets Operator (ESO)** or the **Secrets Store CSI Driver** to sync secrets from AWS Secrets Manager / SSM Parameter Store at runtime.
- **Node Autoscaling**: Pair Pod HPA with **Karpenter** (or Cluster Autoscaler) to provision right-sized EC2 nodes when pods become `Pending`.
- **IAM for Service Accounts**: Use **EKS Pod Identity** or **IRSA** to grant pods least-privilege AWS API access without node-level credentials.

---

## Step 5: Observability Stack Details

### Log Label Cardinality Choices
- **Loki Labels**: Only `service`, `container`, `level` (`debug`/`info`/`warn`/`error`), and `method` (`GET`/`POST`/etc.) are promoted to Loki stream labels in `observability/alloy/config.alloy`. Keeping labels bounded prevents stream explosion and index bloat.
- **Structured Metadata / JSON Fields**: High-cardinality fields such as `path` and `status` are attached as Loki **structured metadata** (and parsed from JSON via `| json` in LogQL), allowing fast filtering in Grafana without creating unbounded streams.

### Alerting Rules & Threshold Rationale (`observability/prometheus/rules/alerts.yml`)
1. **`AppInstanceDown`** (`up{job="devops-app"} == 0`, `for: 1m`): A 1-minute window filters out transient scrape hiccups or brief container restarts while catching real outages immediately.
2. **`HighErrorRate`** (`> 5%` 4xx/5xx ratio over 5m, `for: 2m`): Tolerates isolated client 404s; firing after 2 minutes confirms a sustained regression or bad deploy.
3. **`HostDiskUsageHigh`** (`> 80%`, `for: 5m`): Leaves 20% headroom for logs, container layers, and investigation before disk exhaustion; 5m avoids transient spikes.
4. **`ContainerMemoryNearLimit`** (`> 85%` of configured limit, `for: 3m`): Warns before Linux OOM-killer terminates the container, giving time to scale or investigate leaks.

### Host Mounts & Privileges (Node Exporter & cAdvisor)
- **Node Exporter**: Mounts `/proc` (`:ro`), `/sys` (`:ro`), and `/` (`:ro,rslave`) with `pid: host` so it can read host-level CPU, memory, disk, and network counters without write access.
- **cAdvisor**: Runs `privileged: true` with read-only mounts of `/`, `/var/run`, `/sys`, `/var/lib/docker`, `/dev/disk`, and `/dev/kmsg` to read cgroup v1/v2 metrics and container memory limits from the Docker daemon.

### Troubleshooting Walkthrough: Investigating an Error Spike
> *"An error spike appears on the Application dashboard. How do you find the cause using these tools?"*
1. Open **Application Overview & Logs** in Grafana and inspect the **Error Rate (%)** and **Request Latency** panels to identify the exact time window of the spike.
2. Highlight/zoom into that time range in Grafana; the **Application Error & Warning Logs (Loki)** panel directly below automatically syncs to the same time range and displays only `warn` and `error` logs (`{service="app", level=~"warn|error"} | json`).
3. Inspect the `path`, `status`, `duration_ms`, and `request_id` fields in the Loki log entries (or filter with `| path="/failing-route"`) to see whether the spike is caused by 404s, 500s, or slow downstream calls.
4. Cross-check **Container Metrics (cAdvisor)** and **Host Metrics (Node Exporter)** to rule out CPU throttling, memory pressure near the 256 MB limit, or host disk saturation.

*(Screenshots of the 3 dashboards can be added here after running `docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d`.)*

---

## Step 6: Linux Automation Script (`scripts/system_health.sh`)

```bash
chmod +x scripts/system_health.sh
./scripts/system_health.sh --help
./scripts/system_health.sh --cpu 90 --mem 85 --disk 80
./scripts/system_health.sh --json
```
- **Exit codes**: `0` (healthy), `1` (warning), `2` (critical).
- **Log rotation**: Automatically rotates `health_log.txt` when it exceeds 1 MiB (retaining up to 3 rotated files).
- **Scheduling**: Ready-to-use `scripts/systemd/system-health.service` + `system-health.timer` and `scripts/cron/system-health.cron` (every 5 minutes).

---

## Design Decisions & Trade-Offs

- **Alpine vs. Distroless**: Chose pinned `node:22.14.0-alpine3.21` multi-stage build for small size, predictable semver tagging, and straightforward `HEALTHCHECK` execution. Distroless (`gcr.io/distroless/nodejs22-debian12:nonroot`) removes the shell entirely for an even smaller attack surface, at the cost of harder ad-hoc debugging.
- **EC2 vs. ECS vs. EKS**: Terraform provisions a single EC2 instance (Free Tier eligible) for cost-effective demonstration, while `k8s/` demonstrates container orchestration. In production, **ECS Fargate** minimizes operational overhead for a single service, whereas **EKS** is justified when running many microservices requiring custom networking, service mesh, or multi-team isolation.
- **Tagging & Secrets Strategy**: Images are tagged with both immutable `sha-<short>` and semantic version `v<semver>-<short>` (never relying on `latest`). CI/CD authenticates to AWS via **GitHub OIDC** and deploys via **SSM** (avoiding SSH keys and open port 22).
- **Log Labels**: Only low-cardinality fields (`level`, `method`, `service`) are Loki labels; high-cardinality fields (`path`, `status`) use structured metadata.

## Deployment & Rollback Strategy

1. **Pull Request**: `ci.yml` runs ESLint, unit tests with coverage, Hadolint, ShellCheck, and Trivy (`CRITICAL` fails the build).
2. **Merge to `main`**: `cd.yml` authenticates via OIDC, builds multi-arch (`linux/amd64`, `linux/arm64`) images, pushes immutable tags to ECR, and deploys to EC2 via AWS SSM.
3. **Verification & Auto-Rollback**: The SSM script polls `http://127.0.0.1:8080/health` for up to 60 seconds; if the smoke test fails, it automatically restarts the previous container image tag and fails the pipeline.
4. **Kubernetes**: Uses `maxUnavailable: 0`, `maxSurge: 1`, and `/health` readiness probes, with instant rollback via `kubectl rollout undo`.

## Security Considerations

- **Secrets Management**: Zero hardcoded secrets; `.env` and `k8s/secret.yaml` are gitignored, Grafana password is injected via env vars, and AWS auth uses OIDC + IAM instance profiles.
- **Image Scanning**: Trivy blocks PRs with `CRITICAL` vulnerabilities; ECR `scan_on_push` is enabled.
- **IAM Least Privilege**: EC2 instance profile only allows pulling from the specific ECR repo, writing to the specific CloudWatch Log Group, and SSM core actions.
- **Network Exposure**: Security Group exposes only port `8080` (no SSH port 22). In the observability stack, only Grafana (`3000`) is exposed to the host; all other services communicate over an internal Docker network.

## Rough Monthly AWS Cost Estimate (Production)

| Resource | Specification | Est. Monthly Cost (USD) |
| :--- | :--- | :--- |
| EC2 Instance | 1x `t3.small` (2 vCPU, 2 GB RAM, on-demand) | ~$15.18 |
| EBS Volume | 20 GB `gp3` | ~$1.60 |
| Amazon ECR | ~2 GB stored images | ~$0.20 |
| CloudWatch Logs | ~5 GB/month ingestion + 30d retention | ~$2.65 |
| S3 + DynamoDB (TF State) | Minimal state storage & lock reads/writes | <$0.50 |
| **Total** | | **~$20 / month** |

## What I Would Improve With More Time

- Add **HTTPS/TLS termination** in front of the EC2 app (ALB + ACM or Caddy/Nginx reverse proxy) and restrict direct `8080` access.
- Package the Kubernetes manifests as a **Helm chart** with `values-staging.yaml` and `values-production.yaml`.
- Add **Alertmanager** routing to Slack/Discord and **OpenTelemetry + Grafana Tempo** for distributed tracing.
- Add **Cosign** image signing and SBOM generation in `cd.yml`.

## Note on AI Tool Usage

AI assistance (Antigravity) was used to scaffold boilerplate configuration files, generate initial Prometheus/Grafana dashboard JSONs, and review Bash/Terraform syntax. All architectural decisions, security controls, alerting thresholds, and code were reviewed and verified against the assessment requirements.
