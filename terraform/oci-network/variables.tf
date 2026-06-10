variable "oci_region" {
  description = "OCI region hosting the CDB."
  type        = string
  default     = "eu-frankfurt-1"
}

variable "compartment_ocid" {
  description = "Compartment OCID for the network resources."
  type        = string
}

variable "vcn_cidr" {
  description = "OCI VCN CIDR. MUST NOT overlap the AWS VPC CIDR (10.0.0.0/16)."
  type        = string
  default     = "10.1.0.0/16"

  validation {
    condition     = !startswith(var.vcn_cidr, "10.0.")
    error_message = "vcn_cidr must not overlap the AWS VPC (10.0.0.0/16). See docs/architecture.md."
  }
}

variable "db_subnet_cidr" {
  description = "Subnet CIDR for the CDB (Exascale / Base Database)."
  type        = string
  default     = "10.1.1.0/24"
}

variable "aws_vpc_cidr" {
  description = "AWS VPC CIDR, routed back over the DRG toward EKS."
  type        = string
  default     = "10.0.0.0/16"
}

variable "eks_subnet_cidrs" {
  description = "AWS EKS private subnet CIDRs allowed to reach the CDB listener on 1521."
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "connectivity" {
  description = "Cross-cloud link type: \"fastconnect\" (production) or \"vpn\" (dev/PoC)."
  type        = string
  default     = "vpn"

  validation {
    condition     = contains(["fastconnect", "vpn"], var.connectivity)
    error_message = "connectivity must be \"fastconnect\" or \"vpn\"."
  }
}

variable "cpe_ip_address" {
  description = "Customer-premises (AWS VPN Gateway) public IP for the IPSec VPN. Required when connectivity = vpn."
  type        = string
  default     = ""
}

variable "tags" {
  type = map(string)
  default = {
    Project = "oraoperator-eks-multitenant"
    Managed = "terraform"
  }
}
