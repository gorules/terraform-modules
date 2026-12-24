variable "compartment_id" {
  description = "OCID of the compartment for all resources."
  type        = string
}

variable "region" {
  description = "Region identifier."
  type        = string
  default     = "eu-frankfurt-1"
}

variable "home_region" {
  description = "Home region of the tenancy, when it is not the same as region."
  type        = string
  default     = null
}

variable "oci_profile" {
  description = "Profile in ~/.oci/config."
  type        = string
  default     = "DEFAULT"
}

variable "project_name" {
  description = "Project name used in resource names."
  type        = string
  default     = "gorules"
}

variable "environment" {
  description = "Environment name used in resource names."
  type        = string
  default     = "prod"
}

variable "api_allowed_cidr_blocks" {
  description = "Client ranges allowed to reach the Kubernetes API. Must include the machine that runs Terraform."
  type        = list(string)
}

variable "storage_access_group_id" {
  description = "OCID of the group whose user holds the storage access key."
  type        = string
}
