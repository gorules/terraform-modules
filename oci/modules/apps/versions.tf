terraform {
  required_version = ">= 1.14"

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.1.1"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 3.2.1"
    }
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.8"
    }
  }
}
