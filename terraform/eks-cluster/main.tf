# EKS cluster on Graviton (arm64) node group, in a VPC whose private subnets
# route the OCI VCN CIDR toward a Transit Gateway / VPN attachment (created in
# terraform/oci-network or wired via the tgw_id variable output there).
#
# This uses the community VPC + EKS modules to keep the surface small. The
# cross-cloud routing intent is expressed by the route to var.oci_vcn_cidr.

data "aws_availability_zones" "available" {
  state = "available"
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.8"

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr

  azs             = slice(data.aws_availability_zones.available.names, 0, 2)
  private_subnets = var.private_subnet_cidrs
  public_subnets  = ["10.0.0.0/24", "10.0.1.0/24"]

  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true

  # Tags EKS needs to discover subnets for load balancers.
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }
  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1"
  }

  tags = var.tags
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.8"

  cluster_name    = var.cluster_name
  cluster_version = var.kubernetes_version

  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Graviton (arm64) managed node group. The cluster runs arm64 by default —
  # which is exactly why the LREST broker image must be arm64 too. See
  # ../../docs/arm64-considerations.md
  eks_managed_node_groups = {
    graviton = {
      ami_type       = "AL2023_ARM_64_STANDARD"
      instance_types = var.node_instance_types
      min_size       = 2
      max_size       = 4
      desired_size   = 2
      labels = {
        "kubernetes.io/arch" = "arm64"
      }
    }
  }

  tags = var.tags
}

# Route OCI VCN traffic from the private subnets toward the cross-cloud gateway.
# Replace transit_gateway_id with the TGW/VPN-GW id output by oci-network (or
# pass it in). This is the AWS half of the private path described in
# docs/architecture.md.
resource "aws_route" "to_oci" {
  # Only create the cross-cloud route once the TGW/VPN attachment id is known.
  for_each = var.transit_gateway_id == "" ? toset([]) : toset(module.vpc.private_route_table_ids)

  route_table_id         = each.value
  destination_cidr_block = var.oci_vcn_cidr
  transit_gateway_id     = var.transit_gateway_id
}

variable "transit_gateway_id" {
  description = "Transit Gateway (or VPN) attachment id carrying traffic to OCI. Leave empty to skip the route until the cross-cloud link exists."
  type        = string
  default     = ""
}
