terraform {
  required_version = ">= 1.14"

  required_providers {
    oci = {
      source                = "oracle/oci"
      version               = ">= 10.1"
      configuration_aliases = [oci.home]
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.8"
    }
  }
}
