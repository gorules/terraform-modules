variable "project_id" {
  description = "Google Cloud project ID."
  type        = string
}

variable "region" {
  description = "Google Cloud region."
  type        = string
  default     = "europe-west1"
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

variable "license_key_secret_id" {
  description = "Secret Manager secret that holds the GoRules license key, as projects/<project>/secrets/<name>."
  type        = string
}

variable "network_id" {
  description = "Existing VPC network, as projects/<project>/global/networks/<name>."
  type        = string
}

variable "subnetwork_id" {
  description = "Existing subnet in the region, as projects/<project>/regions/<region>/subnetworks/<name>."
  type        = string
}
