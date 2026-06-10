# Oracle Multitenant: CDB / PDB concepts

A short, opinionated primer on the Oracle multitenant architecture as it applies
to this repo. If you already know Oracle multitenant cold, skip to
[`architecture.md`](architecture.md).

## The container model

Since Oracle 12c, an Oracle database is a **multitenant container database
(CDB)** that holds one or more **pluggable databases (PDBs)**.

```
CDB
├── CDB$ROOT        ← system container: shared metadata, common users, the
│                     redo/undo/control files. You do NOT put app data here.
├── PDB$SEED        ← read-only template used to clone new PDBs fast
├── PDB: tenant_a   ← a fully self-contained database (own data dictionary,
├── PDB: tenant_b     own schemas, own tablespaces, own service name)
└── PDB: ...
```

Key properties that matter for multitenancy:

- A PDB is a **portable, self-contained database**. It has its own data
  dictionary, its own users, its own tablespaces. To an application connecting
  to its service name, a PDB *is* "the database."
- PDBs share the CDB's **instance** (memory, background processes, redo). This is
  why you can run many tenants cheaply: one set of Oracle processes, many
  logical databases.
- The CDB has **common users** (`C##...`) that exist across all containers, and
  each PDB has its own **local users**. The credential boundary between a CDB
  admin and a PDB admin is the foundation of tenant isolation here.

## Why this is the right shape for multi-tenant SaaS

- **Hard data boundary per tenant.** Two tenants in two PDBs cannot see each
  other's data dictionary or schemas. This is stronger than schema-per-tenant in
  a single database.
- **Independent lifecycle.** You can clone, open, close, unplug, and drop one
  tenant's PDB without touching the others. Backup/restore and point-in-time
  recovery can be per-PDB.
- **Density.** One CDB instance can host hundreds of PDBs, so the per-tenant
  overhead is small compared to one VM/instance per tenant.

## PDB lifecycle operations OraOperator drives

The operator's `LRPDB` CRD exposes the PDB lifecycle as a declarative `action`:

| Action   | What it does                                                        |
|----------|---------------------------------------------------------------------|
| `Create` | Creates a new PDB (by default cloned from `PDB$SEED`).              |
| `Open`   | Opens the PDB `READ WRITE` so applications can connect.            |
| `Close`  | Closes the PDB (e.g. for maintenance or before unplug).            |
| `Clone`  | Creates a new PDB as a copy of an existing one.                    |
| `Unplug` | Detaches the PDB to an XML manifest (for moving between CDBs).     |
| `Plug`   | Attaches a previously unplugged PDB.                               |
| `Delete` | Drops the PDB (`INCLUDING DATAFILES` is the irreversible variant). |
| `Map`    | Reconciles operator state with a PDB that already exists in the CDB.|

In this repo each tenant directory carries the three actions that make up the
normal lifecycle: `create_pdb.yaml` (Create), `open_pdb.yaml` (Open), and
`delete_pdb.yaml` (Delete). Clone/plug/unplug are available but not part of the
standard onboarding path.

## How the operator talks to the CDB

OraOperator does **not** open SQL*Net connections from the controller itself.
Instead it stands up a **REST broker pod** (LREST in this repo) that holds the
CDB administrator credential and translates `LRPDB` CRD actions into the
corresponding `CREATE PLUGGABLE DATABASE` / `ALTER PLUGGABLE DATABASE` /
`DROP PLUGGABLE DATABASE` operations against the CDB.

```
LRPDB CRD  ──reconcile──▶  OraOperator controller
                                  │  (calls REST endpoint)
                                  ▼
                          LREST broker pod  ──SQL*Net / REST──▶  external CDB (OCI)
```

The important consequence for this repo: the only component that needs network
reachability to the OCI CDB is the **LREST broker pod**, and the only place the
**CDB admin credential** lives is that pod's namespace. Tenants never get it.

See [`architecture.md`](architecture.md) for how that network path is built and
[`../secrets/README.md`](../secrets/README.md) for how credentials are sourced.
