# ARM64 / Graviton considerations

EKS on Graviton (`arm64`) nodes is cheaper and a sensible default for new
clusters. OraOperator runs fine on Graviton — **except** for one sharp edge that
will cost you an afternoon if you don't know about it: the **LREST broker image
tag**.

## The gotcha

The LREST broker image referenced in Oracle's sample manifests is, by default,
an **`amd64` image** (or a tag whose multi-arch manifest does not actually
include an `arm64` variant for the version you pin). On a Graviton node the
kubelet pulls it, tries to exec it, and the container dies immediately:

```
$ kubectl -n oracle-database-operator logs lrest-broker-xxxx
exec /lrest/entrypoint.sh: exec format error
```

```
$ kubectl -n oracle-database-operator get pod
NAME                  READY   STATUS             RESTARTS   AGE
lrest-broker-xxxx     0/1     CrashLoopBackOff   5          3m
```

`exec format error` is the tell. It is **not** a config problem, a credential
problem, or a network problem — it is the kernel refusing to run an x86-64 binary
on an ARM CPU. People burn hours checking the CDB connect string and Vault wiring
when the container never even started.

## Why it happens

- Container images can be **single-arch** or carry a **multi-arch manifest list**
  that maps `linux/amd64`, `linux/arm64`, etc. to per-arch image digests.
- If the tag you pin is single-arch `amd64`, or its manifest list omits `arm64`,
  the node pulls the only thing available and fails the exec.
- Mixed clusters make it worse: the pod runs fine when scheduled onto an x86 node
  and crashes when it lands on a Graviton node — an intermittent, "works on my
  cluster" failure that looks like flakiness.

## The fix

Three approaches, in order of preference:

### 1. Pin an `arm64`-correct tag explicitly

Pin the image to a tag/digest you have verified contains an `arm64` variant. In
[`../operator/lrest/create_lrest_pod.yaml`](../operator/lrest/create_lrest_pod.yaml)
the broker image is set explicitly and commented:

```yaml
spec:
  # ARM64 / Graviton: this tag must resolve to a linux/arm64 image.
  # Verify with:  docker buildx imagetools inspect <image>:<tag>
  # A bare :latest is NOT safe here — it has bitten us with exec format error.
  lrestImage: container-registry.oracle.com/database/operator:lrest-arm64
  lrestImagePullPolicy: Always
```

> Replace the tag with whatever your registry actually publishes for `arm64`.
> The point is: **pin a verified arm64 tag, never an unqualified `:latest`.**

### 2. Verify the manifest before you deploy

Always confirm a tag is multi-arch (or arm64) before trusting it:

```bash
# Shows the per-platform entries in the manifest list:
docker buildx imagetools inspect container-registry.oracle.com/database/operator:lrest

# or with crane:
crane manifest container-registry.oracle.com/database/operator:lrest | jq '.manifests[].platform'
```

Look for an entry with `"architecture": "arm64"`, `"os": "linux"`. If it isn't
there, that tag will not run on Graviton — full stop.

### 3. Pin the broker to x86 nodes (escape hatch)

If no arm64 image exists for the version you must run, don't fight it — schedule
just the broker onto an `amd64` node pool while keeping everything else on
Graviton:

```yaml
spec:
  nodeSelector:
    kubernetes.io/arch: amd64
```

This is a deliberate, documented exception — not the default. Prefer (1).

## Make it a guardrail, not tribal knowledge

To stop this recurring on every new cluster:

- **Pin by digest** (`@sha256:...`) for the broker image once you've verified the
  arch, so a moving tag can't silently reintroduce the problem.
- Add a CI check (or a Kyverno/OPA policy) that **rejects unqualified `:latest`**
  on the LREST image and warns if the pinned digest lacks an `arm64` entry.
- Keep this doc linked from the broker manifest so the next person finds the fix
  before they find the bug.

## TL;DR

`exec format error` on the LREST broker = wrong-arch image on Graviton. Pin a
verified `arm64` tag (ideally by digest), verify with `imagetools inspect`, and
never rely on `:latest`. If no arm64 image exists yet, pin the broker to an
amd64 node pool as a temporary, documented exception.
