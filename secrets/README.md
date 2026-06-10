# Secrets — sourced from OCI Vault, never committed

**No secret material lives in this repo.** This directory documents how
credentials flow from **OCI Vault** into Kubernetes Secrets that the operator,
the LREST broker, and each tenant consume.

## What credentials exist, and where they live

| Secret (logical)        | Namespace                          | Used by            | Sensitivity |
|-------------------------|------------------------------------|--------------------|-------------|
| CDB administrator       | `oracle-database-operator-system`  | LREST broker only  | **Highest** — can create/drop *any* PDB |
| LREST admin (REST auth) | `oracle-database-operator-system`  | LREST broker       | High        |
| Broker TLS + keypair    | `oracle-database-operator-system`  | LREST broker       | High        |
| `<tenant>` PDB admin    | `<tenant>` (e.g. `tenant-a`)       | that tenant's LRPDB| Per-tenant  |
| `<tenant>` TLS          | `<tenant>`                         | that tenant's LRPDB| Per-tenant  |

**The CDB admin credential never leaves the operator namespace.** This is the
core of the isolation model: tenants can manage their own PDB but cannot reach
the CDB-wide admin that could touch other tenants. See the isolation section in
the [root README](../README.md).

## The flow

```
OCI Vault (secrets + encryption keys)
        │
        │   External Secrets Operator (ESO)  ──or──  CSI Secrets Store driver
        ▼
Kubernetes Secret  (projected into the right namespace)
        ▼
LREST broker / LRPDB  (references it by secretName + key)
```

### Recommended: External Secrets Operator (ESO) + OCI Vault

ESO has an OCI Vault provider. You define a `SecretStore` that authenticates to
OCI (via instance principal or a workload identity), and `ExternalSecret`
resources that pull named Vault secrets into K8s Secrets. The Vault is the source
of truth; rotation in Vault propagates to the cluster.

Example `ExternalSecret` for a tenant's PDB admin password (illustrative — adjust
to your ESO/OCI setup):

```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: tenant-a-pdb-admin-pwd
  namespace: tenant-a
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: oci-vault
    kind: SecretStore
  target:
    name: tenant-a-pdb-admin-pwd      # the K8s Secret create_pdb.yaml references
  data:
    - secretKey: password
      remoteRef:
        key: ocid1.vaultsecret.oc1..aaaa-tenant-a-pdb-admin   # OCID in OCI Vault
```

### Alternative: Secrets Store CSI Driver

The OCI provider for the CSI Secrets Store driver mounts Vault secrets as files
and can sync them to K8s Secrets. Use this if you prefer CSI-mounted secrets over
ESO's controller model.

## Local / PoC only: manual secret creation

For a throwaway PoC where you don't yet have ESO wired up, you can create the
Secrets by hand. **Do not do this in any shared or production cluster**, and
never write the values into a file that could be committed:

```bash
kubectl -n tenant-a create secret generic tenant-a-pdb-admin-pwd \
  --from-literal=password='REPLACE_ME'      # value comes from OCI Vault, typed at the prompt
```

## Rules

- Nothing in `secrets/` is ever a real credential. If you see one, treat it as
  leaked and rotate it in OCI Vault immediately.
- `.gitignore` at the repo root blocks `*.env`, `*.pem`, `*.key`, and the like as
  a backstop — but the real control is "credentials come from Vault, not git."
- Rotate in Vault; let ESO/CSI propagate. Don't hand-edit cluster Secrets.
