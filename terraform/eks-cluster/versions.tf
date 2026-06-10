terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
  }
  # Configure a remote backend (S3 + DynamoDB lock) for real use.
  # backend "s3" {
  #   bucket         = "my-tfstate"
  #   key            = "oraoperator-eks-multitenant/eks-cluster.tfstate"
  #   region         = "eu-north-1"
  #   dynamodb_table = "tf-locks"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region
}
