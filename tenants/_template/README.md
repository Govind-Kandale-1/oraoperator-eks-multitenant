# Tenant template

Copy this directory to onboard a new tenant. Don't edit files here by hand for a
real tenant — use the script, which substitutes `__TENANT__` everywhere:

```bash
./scripts/onboard-tenant.sh tenant-c
```

Each tenant directory contains:

| File              | Purpose                                                      |
|-------------------|--------------------------------------------------------------|
| `namespace.yaml`  | The tenant's namespace.                                      |
| `create_pdb.yaml` | `LRPDB` Create action — provisions the PDB (left CLOSED).   |
| `open_pdb.yaml`   | `LRPDB` Modify action — opens the PDB READ WRITE.           |
| `delete_pdb.yaml` | `LRPDB` Delete action — drops the PDB (offboarding only).   |

`__TENANT__` placeholder appears in resource names, namespaces, the `pdbName`,
and every Secret reference. The PDB name becomes `__TENANT___PDB` (e.g.
`TENANT_C_PDB`).

Credentials referenced here are **not** in this repo — they are projected from
OCI Vault into the tenant namespace. See [`../../secrets/README.md`](../../secrets/README.md).
