variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "name" {
  description = "Cloud Run service name."
  type        = string
}

variable "labels" {
  type = map(string)
}

variable "service_account_email" {
  description = "Service account the service runs as."
  type        = string
}

variable "image" {
  type = string
}

variable "port" {
  description = "Port the container listens on."
  type        = number
}

variable "cpu" {
  description = "vCPU per instance."
  type        = number

  validation {
    condition     = contains([1, 2, 4, 6, 8], var.cpu)
    error_message = "cpu must be one of: 1, 2, 4, 6, 8."
  }
}

variable "memory" {
  description = "Memory per instance, e.g. 512Mi or 2Gi."
  type        = string

  validation {
    condition     = can(regex("^[1-9][0-9]*(Mi|Gi)$", var.memory))
    error_message = "memory must be a whole number of Mi or Gi, e.g. 512Mi or 2Gi."
  }

  # Cloud Run allows up to 4Gi per vCPU. It needs at least 2Gi with 4 vCPU and 4Gi with 6 or 8.
  validation {
    condition = !can(regex("^[1-9][0-9]*(Mi|Gi)$", var.memory)) || (
      tonumber(regex("^[0-9]+", var.memory)) * (endswith(var.memory, "Gi") ? 1024 : 1) >= lookup({ "4" = 2048, "6" = 4096, "8" = 4096 }, tostring(var.cpu), 512) &&
      tonumber(regex("^[0-9]+", var.memory)) * (endswith(var.memory, "Gi") ? 1024 : 1) <= var.cpu * 4096
    )
    error_message = "memory is not valid for the cpu. Allowed: 512Mi to 4Gi with 1 vCPU, 512Mi to 8Gi with 2, 2Gi to 16Gi with 4, 4Gi to 24Gi with 6, 4Gi to 32Gi with 8."
  }
}

variable "min_instances" {
  type = number

  validation {
    condition     = var.min_instances >= 1 && var.min_instances <= var.max_instances
    error_message = "min_instances must be at least 1 and not more than max_instances."
  }
}

variable "max_instances" {
  type = number
}

variable "cpu_target" {
  description = "Average CPU utilization percentage that triggers scaling."
  type        = number

  validation {
    condition     = var.cpu_target >= 10 && var.cpu_target <= 90
    error_message = "cpu_target must be between 10 and 90."
  }
}

variable "ingress" {
  type = string
}

variable "subnetwork" {
  description = "Subnet for private egress. Null keeps the service off the VPC."
  type        = string
  default     = null
}

variable "env" {
  type = list(object({ name = string, value = string }))
}

variable "secrets" {
  description = "Secret Manager secrets exposed as environment variables, keyed by variable name."
  type        = map(string)

  validation {
    condition     = alltrue([for id in values(var.secrets) : can(regex("^projects/[^/]+/secrets/[^/]+(/versions/[^/]+)?$", id))])
    error_message = "Each secret must be a Secret Manager ID: projects/<project>/secrets/<name>, optionally followed by /versions/<version>."
  }
}

variable "secret_versions" {
  description = "Secret versions keyed by variable name. Overrides the version in the ID."
  type        = map(string)
  default     = {}
}

variable "notification_channels" {
  type = list(string)
}
