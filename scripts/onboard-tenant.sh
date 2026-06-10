#!/usr/bin/env bash
#
# onboard-tenant.sh <tenant-name>
#
# Onboards a new tenant by materializing tenants/<tenant>/ from the _template,
# substituting the tenant name, and committing it. The ArgoCD ApplicationSet
# (gitops/argocd/tenant-appset.yaml) then generates the tenant's Application and
# reconciles its PDB automatically — no kubectl apply needed.
#
# Tenant name rules: lowercase letters, digits, hyphens (DNS-1123 label), since
# it becomes a namespace. The PDB name derives as <TENANT>_PDB (uppercased,
# hyphens -> underscores).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE_DIR="${REPO_ROOT}/tenants/_template"

tenant="${1:-}"
if [[ -z "${tenant}" ]]; then
  echo "usage: $0 <tenant-name>   (e.g. tenant-c)" >&2
  exit 2
fi

if [[ ! "${tenant}" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
  echo "error: '${tenant}' is not a valid DNS-1123 label (lowercase alphanumeric + hyphens)." >&2
  exit 2
fi

dest="${REPO_ROOT}/tenants/${tenant}"
if [[ -e "${dest}" ]]; then
  echo "error: ${dest} already exists — tenant '${tenant}' looks onboarded." >&2
  exit 1
fi

echo ">> Creating tenants/${tenant} from _template"
cp -r "${TEMPLATE_DIR}" "${dest}"
rm -f "${dest}/README.md"   # template-only doc; not needed per tenant

# Substitute __TENANT__ everywhere. macOS/BSD vs GNU sed differ on -i; use a
# portable in-place edit via a temp file.
while IFS= read -r -d '' f; do
  sed "s/__TENANT__/${tenant}/g" "${f}" > "${f}.tmp" && mv "${f}.tmp" "${f}"
done < <(find "${dest}" -type f -name '*.yaml' -print0)

echo ">> Generated:"
find "${dest}" -type f | sed "s#${REPO_ROOT}/#  #"

# Commit so ArgoCD (which syncs from git) sees the new tenant. Requires a clean-
# ish working tree; we only add the new directory.
if command -v git >/dev/null && git -C "${REPO_ROOT}" rev-parse --git-dir >/dev/null 2>&1; then
  echo ">> Committing tenant directory"
  git -C "${REPO_ROOT}" add "tenants/${tenant}"
  git -C "${REPO_ROOT}" commit -m "Onboard ${tenant}: create + open PDB via OraOperator"
  echo ">> Push to trigger ArgoCD:  git -C ${REPO_ROOT} push"
else
  echo ">> NOTE: not a git repo — skipping commit. Commit tenants/${tenant} to trigger ArgoCD."
fi

cat <<EOF

Done. Next:
  1. Ensure OCI Vault secrets for ${tenant} are projected into namespace '${tenant}'
     (see secrets/README.md): ${tenant}-pdb-admin-user, ${tenant}-pdb-admin-pwd, ${tenant}-tls
  2. git push — ArgoCD reconciles tenants/${tenant} (Create then Open the PDB).
  3. Watch:  kubectl -n ${tenant} get lrpdb -w
EOF
