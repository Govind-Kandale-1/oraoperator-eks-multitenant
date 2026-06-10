# Architecture

This document describes the full cross-cloud architecture: how an EKS cluster on
AWS drives Oracle PDB lifecycle against a CDB that lives on OCI, and how the two
clouds are wired together privately.

## High-level topology

```
                    AWS                                            OCI
┌──────────────────────────────────────┐        ┌──────────────────────────────────────┐
│ VPC  10.0.0.0/16                       │        │ VCN  10.1.0.0/16                       │
│                                        │        │                                        │
│  ┌──────────────────────────────────┐ │        │  ┌──────────────────────────────────┐ │
│  │ EKS (private subnets, Graviton)  │ │        │  │ Exascale / Base Database (CDB)    │ │
│  │                                  │ │        │  │  listener 1521 (SQL*Net/TLS)     │ │
│  │  oracle-database-operator ns     │ │        │  │  scan / private endpoint          │ │
│  │   ├── operator controller        │ │        │  └───────────────▲──────────────────┘ │
│  │   └── LREST broker pod ───────────┼─┼────────┼──────────────────┘                    │
│  │                                  │ │ private │   private subnet 10.1.1.0/24           │
│  │  tenant-a ns: LRPDB + Secret     │ │  routes │                                        │
│  │  tenant-b ns: LRPDB + Secret     │ │        │                                        │
│  └──────────────────────────────────┘ │        │                                        │
│           │                            │        │           ▲                            │
│  ┌────────▼─────────┐                  │        │  ┌────────┴─────────┐                  │
│  │ Virtual Private  │   FastConnect    │        │  │ Dynamic Routing  │                  │
│  │ Gateway / TGW    │◀════ or VPN ════▶│  ◀═════▶│  │ Gateway (DRG)    │                  │
│  └──────────────────┘                  │        │  └──────────────────┘                  │
└────────────────────────────────────────┘        └────────────────────────────────────────┘
```

Traffic from the LREST broker to the CDB listener **never traverses the public
internet**. It rides either a FastConnect circuit or an IPSec VPN between the AWS
edge (Transit Gateway / VPN Gateway) and the OCI **Dynamic Routing Gateway
(DRG)**.

## The two connectivity options

### Option A — FastConnect (production)

OCI FastConnect provides a dedicated, private Layer-3 connection. Paired with AWS
Direct Connect (or a partner like Megaport/Equinix that fronts both), you get a
private circuit with predictable latency and no internet exposure.

Use when:
- This is production with real SLAs.
- You need consistent low latency for chatty SQL*Net traffic.
- Bandwidth is high enough that VPN throughput limits would bite.

Provisioned in [`../terraform/oci-network/`](../terraform/oci-network/) (the DRG,
FastConnect virtual circuit, and OCI-side route tables / security lists). The AWS
side (Direct Connect gateway association, Transit Gateway routes) is in
[`../terraform/eks-cluster/`](../terraform/eks-cluster/) outputs and the network
module.

### Option B — IPSec VPN (dev / PoC / lower cost)

A site-to-site IPSec VPN between the AWS VPN Gateway and the OCI DRG. Two
redundant tunnels. Cheaper and faster to stand up than FastConnect, at the cost
of throughput and jitter.

Use when:
- Dev/test, PoC, or a demo of this reference architecture.
- You don't yet have a Direct Connect / FastConnect physical cross-connect.

Both options terminate on the same OCI DRG and present the OCI VCN's private
endpoint to the AWS side. The EKS broker pod sees only a private IP for the CDB
listener.

## Routing and CIDR planning

- AWS VPC: `10.0.0.0/16`, EKS nodes in private subnets `10.0.10.0/24`,
  `10.0.11.0/24`.
- OCI VCN: `10.1.0.0/16`, database subnet `10.1.1.0/24`.
- **No overlap** — overlapping CIDRs make the cross-cloud route undecidable.
  This is the single most common day-1 mistake; the Terraform enforces distinct
  ranges via variables with validation.
- AWS route tables send `10.1.0.0/16` to the Transit/VPN Gateway.
- OCI route tables send `10.0.0.0/16` to the DRG.
- OCI security lists / NSGs allow `1521` (and `8888` if REST is used) **only**
  from the AWS EKS subnet CIDRs.

## DNS resolution across clouds

The CDB connect string references the database by its OCI private endpoint or
SCAN name. EKS pods must resolve that name to the **private** OCI IP:

- Simplest: use the OCI private IP directly in the broker's TNS connect string
  (no cross-cloud DNS needed).
- Cleaner: a CoreDNS forward rule for the OCI private DNS zone, or Route 53
  inbound/outbound resolver endpoints pointing at the OCI VCN resolver.

This repo defaults to the **private-IP connect string** to keep the moving parts
minimal; the broker's TNS_ADMIN / connect string is set in
[`../operator/lrest/create_lrest_pod.yaml`](../operator/lrest/create_lrest_pod.yaml).

## Component responsibilities

| Component                 | Where      | Responsibility                                              |
|---------------------------|------------|-------------------------------------------------------------|
| EKS cluster               | AWS        | Runs the operator, broker, and tenant CRDs.                |
| OraOperator controller    | AWS / EKS  | Reconciles `LREST` / `LRPDB` CRDs.                         |
| LREST broker pod          | AWS / EKS  | Holds CDB admin cred; executes PDB DDL over SQL*Net/REST.  |
| Exascale / Base DB (CDB)  | OCI        | The container database hosting all tenant PDBs.            |
| DRG + FastConnect/VPN     | OCI ⇄ AWS  | Private L3 path between the two clouds.                    |
| OCI Vault                 | OCI        | Source of truth for CDB and PDB credentials.              |
| ArgoCD                    | AWS / EKS  | Reconciles per-tenant `LRPDB` from git (GitOps).          |

## Failure-mode notes

- **Cross-cloud link down** → broker cannot reach the CDB → `LRPDB` reconciles
  stall and report errors, but already-open PDBs keep serving application traffic
  if those apps connect directly to the CDB. The operator is a control-plane
  dependency, not a data-plane one.
- **Broker pod on the wrong arch** → `CrashLoopBackOff` before it ever reaches
  the CDB. See [`arm64-considerations.md`](arm64-considerations.md).
- **CIDR overlap** → packets to the CDB get routed locally inside the VPC and
  never reach the DRG. Diagnosable with a `traceroute` from a debug pod.
