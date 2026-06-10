#!/usr/bin/env bash
#
# offboard-tenant.sh <tenant-name>
#
# Offboards a tenant: closes the PDB, drops it (INCLUDING DATAFILES), then
# removes the tenant directory so ArgoCD prunes the Application.
#
# DESTRUCTIVE. Dropping a PDB with INCLUDING DATAFILES is irreversible short of a
# CDB restore. Requires explicit confirmation.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

tenant="${1:-}"
if [[ -z "${tenant}" ]]; then
  echo "usage: $0 <tenant-name>" >&2
  exit 2
fi

dir="${REPO_ROOT}/tenants/${tenant}"
if [[ ! -d "${dir}" ]]; then
  echo "error: no such tenant directory: tenants/${tenant}" >&2
  exit 1
fi

echo "!! This will DROP the PDB for '${tenant}' INCLUDING DATAFILES. This cannot be undone."
read -r -p "Type the tenant name to confirm: " confirm
if [[ "${confirm}" != "${tenant}" ]]; then
  echo "Aborted." >&2
  exit 1
fi

# 1. Close the PDB (set state CLOSE) so the drop is clean. We reuse open_pdb.yaml
#    but flip the action via a kubectl patch on the live resource.
echo ">> Closing PDB for ${tenant}"
kubectl -n "${tenant}" patch lrpdb "${tenant}-pdb" --type merge \
  -p '{"spec":{"action":"Modify","pdbState":"CLOSE","modifyOption":"IMMEDIATE"}}' || true

# 2. Apply the Delete action.
echo ">> Deleting PDB for ${tenant}"
kubectl apply -f "${dir}/delete_pdb.yaml"

# 3. Remove the tenant directory and commit so ArgoCD prunes the Application.
echo ">> Removing tenants/${tenant} from git"
if command -v git >/dev/null && git -C "${REPO_ROOT}" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "${REPO_ROOT}" rm -r "tenants/${tenant}"
  git -C "${REPO_ROOT}" commit -m "Offboard ${tenant}: drop PDB and remove tenant"
  echo ">> Push to let ArgoCD prune:  git -C ${REPO_ROOT} push"
else
  rm -rf "${dir}"
  echo ">> NOTE: not a git repo — removed directory locally."
fi

cat <<EOF

Done. Remember to:
  - Revoke/rotate ${tenant} secrets in OCI Vault.
  - Confirm the PDB is gone:  kubectl -n ${tenant} get lrpdb 2>/dev/null || echo "namespace pruned"
EOF
