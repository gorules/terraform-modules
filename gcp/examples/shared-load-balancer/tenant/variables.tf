variable "project_id" {
  description = "Google Cloud project ID, the same as the owner's."
  type        = string
}

variable "region" {
  description = "Google Cloud region."
  type        = string
  default     = "europe-west1"
}

variable "project_name" {
  description = "Project name used in resource names, e.g. the tenant."
  type        = string
}

variable "environment" {
  description = "Environment name used in resource names."
  type        = string
  default     = "prod"
}

variable "domain" {
  description = "Domain of the Agent, served by the owner's load balancer."
  type        = string
}
