output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "vpc_id" {
  description = "VPC id (needed by oci-network for the cross-cloud attachment)."
  value       = module.vpc.vpc_id
}

output "private_subnet_cidrs" {
  description = "Private subnet CIDRs — allow these in the OCI security list for port 1521."
  value       = var.private_subnet_cidrs
}

output "configure_kubectl" {
  description = "Command to update kubeconfig for this cluster."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}
