# OCI-side network for cross-cloud connectivity to EKS.
#
# Builds: VCN + DB subnet, a Dynamic Routing Gateway (DRG) as the cross-cloud
# anchor, and EITHER an IPSec VPN (dev/PoC) OR a FastConnect virtual circuit
# (production), selected by var.connectivity. Security lists allow the EKS
# subnets to reach the CDB listener on 1521 (and 8888 for REST) — nothing else.

resource "oci_core_vcn" "this" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "oraoperator-vcn"
  dns_label      = "oraoperator"
  freeform_tags  = var.tags
}

# Dynamic Routing Gateway — the OCI anchor for both VPN and FastConnect.
resource "oci_core_drg" "this" {
  compartment_id = var.compartment_ocid
  display_name   = "oraoperator-drg"
  freeform_tags  = var.tags
}

resource "oci_core_drg_attachment" "vcn" {
  drg_id       = oci_core_drg.this.id
  vcn_id       = oci_core_vcn.this.id
  display_name = "oraoperator-vcn-attach"
}

# Route table sending AWS-bound traffic to the DRG.
resource "oci_core_route_table" "to_aws" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.this.id
  display_name   = "rt-to-aws"

  route_rules {
    destination       = var.aws_vpc_cidr
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_drg.this.id
  }
  freeform_tags = var.tags
}

# Security list: allow ONLY the EKS subnets to reach the CDB listener.
resource "oci_core_security_list" "db" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.this.id
  display_name   = "sl-cdb"

  dynamic "ingress_security_rules" {
    for_each = var.eks_subnet_cidrs
    content {
      protocol = "6" # TCP
      source   = ingress_security_rules.value
      tcp_options {
        min = 1521
        max = 1521
      }
    }
  }

  # Optional REST (8888) — only if you expose LREST/ORDS REST across the link.
  dynamic "ingress_security_rules" {
    for_each = var.eks_subnet_cidrs
    content {
      protocol = "6"
      source   = ingress_security_rules.value
      tcp_options {
        min = 8888
        max = 8888
      }
    }
  }

  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
  freeform_tags = var.tags
}

resource "oci_core_subnet" "db" {
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.this.id
  cidr_block        = var.db_subnet_cidr
  display_name      = "subnet-cdb"
  dns_label         = "cdb"
  route_table_id    = oci_core_route_table.to_aws.id
  security_list_ids = [oci_core_security_list.db.id]
  # Private subnet — no public access to the database.
  prohibit_public_ip_on_vnic = true
  freeform_tags              = var.tags
}

# ---------------------------------------------------------------------------
# Option B: IPSec VPN (dev / PoC) — created when connectivity = "vpn"
# ---------------------------------------------------------------------------
resource "oci_core_cpe" "aws" {
  count          = var.connectivity == "vpn" ? 1 : 0
  compartment_id = var.compartment_ocid
  ip_address     = var.cpe_ip_address
  display_name   = "cpe-aws-vpn-gw"
  freeform_tags  = var.tags
}

resource "oci_core_ipsec" "aws" {
  count          = var.connectivity == "vpn" ? 1 : 0
  compartment_id = var.compartment_ocid
  cpe_id         = oci_core_cpe.aws[0].id
  drg_id         = oci_core_drg.this.id
  display_name   = "ipsec-to-aws"
  static_routes  = [var.aws_vpc_cidr]
  freeform_tags  = var.tags
}

# ---------------------------------------------------------------------------
# Option A: FastConnect (production) — created when connectivity = "fastconnect"
# ---------------------------------------------------------------------------
# A real FastConnect virtual circuit is provider/partner-specific (provider
# OCID, bandwidth, BGP peering). Left as a documented stub so `connectivity =
# "fastconnect"` plans cleanly; fill in your provider details before apply.
#
# resource "oci_core_virtual_circuit" "aws" {
#   count                = var.connectivity == "fastconnect" ? 1 : 0
#   compartment_id       = var.compartment_ocid
#   type                 = "PRIVATE"
#   gateway_id           = oci_core_drg.this.id
#   bandwidth_shape_name = "1 Gbps"
#   provider_service_id  = "<partner-provider-service-ocid>"
#   cross_connect_mappings {
#     customer_bgp_peering_ip = "10.255.255.1/30"
#     oracle_bgp_peering_ip   = "10.255.255.2/30"
#   }
#   freeform_tags = var.tags
# }
