# terraform/eks-cluster

Provisions the AWS side: a VPC and an EKS cluster with a **Graviton (arm64)**
managed node group, plus a route sending the OCI VCN CIDR toward the cross-cloud
gateway.

## Usage

```bash
terraform init
terraform plan -out tf.plan
terraform apply tf.plan

# then:
aws eks update-kubeconfig --region <region> --name <cluster_name>
```

## Cross-cloud wiring

This module creates the AWS-side **route** to OCI but expects the Transit
Gateway / VPN attachment to come from [`../oci-network`](../oci-network) (or your
existing networking). Pass its id in:

```bash
terraform apply -var "transit_gateway_id=tgw-0123456789abcdef0"
```

Leave `transit_gateway_id` empty on the first apply if the link doesn't exist
yet — the route is skipped until you provide it.

## ARM64 note

The node group is `AL2023_ARM_64_STANDARD` on purpose — Graviton is the default
here. That makes the LREST broker image's architecture a hard requirement, not a
nice-to-have: see [`../../docs/arm64-considerations.md`](../../docs/arm64-considerations.md).

## CIDR safety

`vpc_cidr` has a validation rule rejecting anything in `10.1.x` to prevent
overlap with the OCI VCN. Overlapping CIDRs are the most common reason the
cross-cloud route silently fails.
