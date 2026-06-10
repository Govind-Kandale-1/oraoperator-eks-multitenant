# terraform/oci-network

Provisions the OCI side of the cross-cloud link: a VCN, a private DB subnet, a
Dynamic Routing Gateway (DRG), and **either** an IPSec VPN **or** a FastConnect
virtual circuit toward AWS. Security lists permit only the EKS subnets to reach
the CDB listener on `1521`.

## Choose your link

```bash
# Dev / PoC — IPSec VPN (default):
terraform apply \
  -var "compartment_ocid=ocid1.compartment.oc1..xxxx" \
  -var "connectivity=vpn" \
  -var "cpe_ip_address=<AWS VPN Gateway public IP>"

# Production — FastConnect (fill in the virtual_circuit stub in main.tf first):
terraform apply \
  -var "compartment_ocid=ocid1.compartment.oc1..xxxx" \
  -var "connectivity=fastconnect"
```

## How it ties to AWS

- `drg_id` output → not directly consumed by AWS, but the VPN tunnel details
  (shared secret, Oracle tunnel IPs) configure the **AWS VPN Gateway** /
  Transit Gateway attachment. For FastConnect, BGP peering is set on both ends.
- The AWS side route to `vcn_cidr` is created in
  [`../eks-cluster`](../eks-cluster) via its `transit_gateway_id` variable.

## Guardrails

- `vcn_cidr` validation rejects `10.0.x` to avoid overlap with the AWS VPC.
- The DB subnet is private (`prohibit_public_ip_on_vnic = true`) — the CDB is
  never internet-reachable.
- Ingress is restricted to the EKS subnet CIDRs on `1521` (+ optional `8888`).

See [`../../docs/architecture.md`](../../docs/architecture.md) for the full
topology and the DNS-resolution options.
