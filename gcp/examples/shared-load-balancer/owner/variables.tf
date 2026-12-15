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

variable "domain" {
  description = "Domain of the Agent in this stack."
  type        = string
}

variable "attached_agents" {
  description = "Agents of the tenant stacks, keyed by a fixed name."
  type = map(object({
    domain             = string
    backend_service_id = string
    certificate_id     = optional(string)
  }))
  default = {}
}
