# oraoperator-eks-multitenant

A reference implementation for managing Oracle **Pluggable Databases (PDBs)** on
**Amazon EKS** using the [Oracle Database Operator for Kubernetes
(OraOperator)](https://github.com/oracle/oracle-database-operator) — where the
**Container Database (CDB)** lives *outside* the cluster, on **Oracle Cloud
Infrastructure (OCI)** (Exascale or Base Database Service), reached across a
private cross-cloud link.

Most OraOperator examples assume the CDB is in-cluster or on the same cloud.
This repo does not. It treats the CDB as an external, managed service on OCI and
drives PDB lifecycle from Kubernetes on AWS — declaratively, per tenant, through
GitOps.

---

## Why this repo exists

Three things you won't find together in other OraOperator examples:

1. **Cross-cloud connectivity is explicit.** The CDB is an OCI-managed Exascale
   or Base Database. EKS reaches it over FastConnect or an IPSec VPN. The
   network path is provisioned in Terraform, not hand-waved. See
   [`docs/architecture.md`](docs/architecture.md).

2. **ARM64 is handled correctly.** The REST broker image (LREST) does not ship a
   multi-arch manifest you can rely on by default. On Graviton (`arm64`) EKS
   nodes the broker pod silently `CrashLoopBackOff`s with `exec format error`
   unless you pin the right tag. This is documented with the fix in
   [`docs/arm64-considerations.md`](docs/arm64-considerations.md).

3. **PDB lifecycle is GitOps-managed.** Each tenant is one ArgoCD `Application`,
   generated from an `ApplicationSet`. Creating, opening, and deleting a PDB is a
   git commit, not a `kubectl` session. See [`gitops/`](gitops/).

---

## Architecture at a glance

```
            AWS                                          OCI
 ┌───────────────────────────┐         ┌──────────────────────────────────┐
 │  EKS cluster (Graviton)   │         │  Exascale / Base Database (CDB)    │
 │                           │         │                                    │
 │  ┌─────────────────────┐  │         │   ┌────────────────────────────┐   │
 │  │ oracle-database-    │  │         │   │  CDB$ROOT                   │   │
 │  │ operator            │  │         │   │   ├── PDB: tenant_a         │   │
 │  └─────────┬───────────┘  │         │   │   ├── PDB: tenant_b         │   │
 │            │              │         │   │   └── PDB: ...              │   │
 │  ┌─────────▼───────────┐  │  TLS    │   └────────────────────────────┘   │
 │  │ LREST broker pod    │──┼─────────┼──▶ SQL*Net / REST on 1521/8888    │
 │  └─────────────────────┘  │ private │                                    │
 └───────────┬───────────────┘  link   └──────────────────────────────────┘
             │                              ▲
             │   FastConnect or IPSec VPN   │
             └──────────────────────────────┘
            (AWS VPC  ⇄  OCI VCN, private routing only)
```

Full diagram and routing detail: [`docs/architecture.md`](docs/architecture.md).

---

## Why LREST over ORDS

OraOperator can broker CDB operations through two controllers:

- **ORDS-based** (`CDB` / `PDB` CRDs) — runs Oracle REST Data Services, a full
  Java/Tomcat stack. Heavier image, slower cold start, more attack surface, and
  more memory per broker pod than we need for pure PDB lifecycle management.
- **LREST-based** (`LREST` / `LRPDB` CRDs) — a lightweight REST broker purpose-
  built for the operator. Smaller image, faster start, fewer moving parts.

For this use case the broker only ever does PDB create/open/close/clone/delete
against an external CDB — we are not exposing ORDS to applications. The lighter
LREST path is the right tool: less to run, less to patch, less to break. This
repo standardizes on **`LREST` / `LRPDB`**. (Filenames keep the friendly
`pdb` wording; the `kind:` inside them is `LRPDB`.)

---

## Tenant isolation model

Isolation here is about **credentials and database identity**, not just
Kubernetes namespaces:

- Each tenant gets its **own PDB** inside the shared CDB — a hard Oracle
  multitenant boundary (separate data dictionary, separate users, separate
  tablespaces).
- Each tenant's PDB admin credentials live in their **own Kubernetes namespace**
  as Secrets, sourced from **OCI Vault** (never committed — see
  [`secrets/README.md`](secrets/README.md)).
- The **CDB administrator** credential (used by the broker to create/drop PDBs)
  lives only in the operator's namespace and is never exposed to tenant
  namespaces.
- RBAC restricts each tenant's ArgoCD `Application` to its own namespace, so one
  tenant cannot reconcile another tenant's `LRPDB`.

Namespace scoping alone is not isolation — a shared CDB admin credential leaking
into a tenant namespace would defeat it. The split-credential model above is the
actual boundary.

---

## Repository layout

```
oraoperator-eks-multitenant/
├── docs/            Concepts, architecture, ARM64 gotcha
├── terraform/       EKS cluster + OCI cross-cloud network (FastConnect/VPN)
├── operator/        Operator install, RBAC, and the LREST broker pod
├── tenants/         One directory per tenant + a _template to copy
├── secrets/         How to wire OCI Vault → K8s Secrets (no secrets here)
├── gitops/          ArgoCD app-of-apps + per-tenant ApplicationSet
└── scripts/         onboard-tenant.sh / offboard-tenant.sh
```

---

## Onboard a new tenant (end to end)

The short version — full prerequisites in [`docs/architecture.md`](docs/architecture.md):

1. **Provision once** (cluster + network), if not already done:
   ```bash
   cd terraform/eks-cluster   && terraform apply
   cd ../oci-network          && terraform apply
   ```
2. **Install the operator** (cert-manager → operator → RBAC → LREST broker):
   ```bash
   kubectl apply -f operator/install/cert-manager.yaml
   kubectl apply -f operator/install/oracle-database-operator.yaml
   kubectl apply -f operator/rbac/
   kubectl apply -f operator/lrest/create_lrest_pod.yaml
   ```
3. **Onboard the tenant** — creates the PDB and registers the ArgoCD app in one
   shot:
   ```bash
   ./scripts/onboard-tenant.sh tenant-c
   ```
   This copies `tenants/_template/`, substitutes the tenant name, commits the new
   `tenants/tenant-c/` directory, and the `ApplicationSet` in
   [`gitops/argocd/tenant-appset.yaml`](gitops/argocd/tenant-appset.yaml) picks
   it up automatically.

Offboarding (close + delete PDB, remove the app) is the mirror image:
```bash
./scripts/offboard-tenant.sh tenant-c
```

---

## Status

This is a **reference implementation**, not a turnkey product. The manifests are
real and the structure is production-shaped, but you must supply your own OCI
CDB endpoint, Vault secrets, and FastConnect/VPN parameters. Read the docs
before applying anything against a real CDB.

## License

Apache-2.0. OraOperator and Oracle Database are Oracle products under their own
licenses.
