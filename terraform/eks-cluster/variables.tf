variable "aws_region" {
  description = "AWS region for the EKS cluster."
  type        = string
  default     = "eu-north-1"
}

variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
  default     = "oraoperator-eks"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.30"
}

variable "vpc_cidr" {
  description = "CIDR for the AWS VPC. MUST NOT overlap the OCI VCN CIDR."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    # Hard guard against the #1 cross-cloud mistake: overlapping with the OCI
    # 10.1.0.0/16 VCN used in terraform/oci-network.
    condition     = !startswith(var.vpc_cidr, "10.1.")
    error_message = "vpc_cidr must not overlap the OCI VCN (10.1.0.0/16). See docs/architecture.md."
  }
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs for EKS nodes (Graviton)."
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "node_instance_types" {
  description = "Graviton (arm64) instance types for the managed node group."
  type        = list(string)
  default     = ["m7g.large"]
}

variable "oci_vcn_cidr" {
  description = "OCI VCN CIDR, routed toward the cross-cloud gateway. Must match terraform/oci-network."
  type        = string
  default     = "10.1.0.0/16"
}

variable "tags" {
  description = "Common tags."
  type        = map(string)
  default = {
    Project = "oraoperator-eks-multitenant"
    Managed = "terraform"
  }
}
