terraform {
  required_version = ">= 1.5.0"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 5.30"
    }
  }
  # backend "s3" { ... }  # share state backend with eks-cluster if desired
}

provider "oci" {
  # Auth via OCI config file / instance principal / env vars.
  # tenancy_ocid, user_ocid, fingerprint, private_key_path, region
  region = var.oci_region
}
