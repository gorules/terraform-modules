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

variable "license_key_secret_id" {
  description = "Secret Manager secret that holds the GoRules license key, as projects/<project>/secrets/<name>."
  type        = string
}
