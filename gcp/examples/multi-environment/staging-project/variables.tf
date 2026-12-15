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

variable "brms_service_account_email" {
  description = "BRMS service account from the management project."
  type        = string
}
