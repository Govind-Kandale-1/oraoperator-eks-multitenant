output "vcn_id" {
  description = "OCI VCN id."
  value       = oci_core_vcn.this.id
}

output "drg_id" {
  description = "DRG id — the cross-cloud anchor."
  value       = oci_core_drg.this.id
}

output "db_subnet_id" {
  description = "Subnet id where the CDB (Exascale / Base DB) should live."
  value       = oci_core_subnet.db.id
}

output "vpn_tunnel_info_hint" {
  description = "When connectivity=vpn, read tunnel/shared-secret details from the IPSec connection in the OCI console to configure the AWS VPN Gateway."
  value       = var.connectivity == "vpn" ? "IPSec connection created: ${try(oci_core_ipsec.aws[0].id, "n/a")}" : "FastConnect selected — configure the virtual circuit stub in main.tf"
}
