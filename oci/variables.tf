variable "project_name" {
  description = "Project name used in resource names."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", var.project_name)) && length(var.project_name) <= 32
    error_message = "project_name must be 2-32 characters, lowercase alphanumeric with hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "Environment name used in resource names, e.g. dev, staging, prod."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", var.environment)) && length(var.environment) <= 16
    error_message = "environment must be 2-16 characters, lowercase alphanumeric with hyphens, starting with a letter."
  }
}

variable "region" {
  description = "Region identifier, e.g. eu-frankfurt-1."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+(-[a-z]+)*-[0-9]+$", var.region))
    error_message = "region must be a region identifier, e.g. eu-frankfurt-1."
  }
}

variable "compartment_id" {
  description = "OCID of the compartment for all resources."
  type        = string

  validation {
    condition     = can(regex("^ocid1\\.compartment\\.", var.compartment_id))
    error_message = "compartment_id must be a compartment OCID. The root compartment is not supported."
  }
}

variable "tags" {
  description = "Freeform tags, merged with Project, Environment and ManagedBy."
  type        = map(string)
  default     = {}
}

variable "vcn" {
  description = "Create a VCN or use an existing one."
  type = object({
    create            = optional(bool, true)
    cidr              = optional(string, "10.0.0.0/16")
    internal          = optional(bool, false)
    nat_gateway       = optional(bool, true)
    routes            = optional(map(string), {})
    id                = optional(string)
    private_subnet_id = optional(string)
    lb_subnet_id      = optional(string)
  })
  default = {}

  validation {
    condition     = !var.vcn.create || try(tonumber(split("/", var.vcn.cidr)[1]) >= 16 && tonumber(split("/", var.vcn.cidr)[1]) <= 20 && can(cidrhost(var.vcn.cidr, 0)), false)
    error_message = "vcn.cidr must be a CIDR block between /16 and /20."
  }

  validation {
    condition     = var.vcn.create || (var.vcn.id != null && var.vcn.private_subnet_id != null && var.vcn.lb_subnet_id != null)
    error_message = "vcn.id, vcn.private_subnet_id and vcn.lb_subnet_id are required when vcn.create = false."
  }

  validation {
    condition     = !var.vcn.create || (var.vcn.id == null && var.vcn.private_subnet_id == null && var.vcn.lb_subnet_id == null)
    error_message = "Set vcn.create = false to use an existing VCN."
  }

  validation {
    condition     = alltrue([for cidr, gateway_id in var.vcn.routes : can(cidrnetmask(cidr)) && startswith(gateway_id, "ocid1.")]) && (var.vcn.create || length(var.vcn.routes) == 0)
    error_message = "vcn.routes maps IPv4 CIDR blocks to gateway OCIDs. It only applies to a VCN the module creates."
  }

  validation {
    condition     = var.vcn.private_subnet_id == null || var.vcn.private_subnet_id != var.vcn.lb_subnet_id
    error_message = "vcn.private_subnet_id and vcn.lb_subnet_id must be different subnets."
  }
}

variable "cluster" {
  description = "OKE cluster and its nodes."
  type = object({
    api_allowed_cidr_blocks = list(string)
    api_internal            = optional(bool, false)
    kubernetes_version      = optional(string)
    services_cidr           = optional(string, "10.96.0.0/16")
    node_count              = optional(number, 2)
    node_shape              = optional(string, "VM.Standard.E5.Flex")
    node_ocpus              = optional(number, 2)
    node_memory             = optional(number, 16)
    node_image_id           = optional(string)
  })

  validation {
    condition     = alltrue([for c in var.cluster.api_allowed_cidr_blocks : can(cidrnetmask(c))])
    error_message = "cluster.api_allowed_cidr_blocks must contain valid IPv4 CIDR blocks."
  }

  validation {
    condition     = var.cluster.api_internal || length(var.cluster.api_allowed_cidr_blocks) > 0
    error_message = "cluster.api_allowed_cidr_blocks must include the address Terraform runs from."
  }

  validation {
    condition     = can(cidrnetmask(var.cluster.services_cidr))
    error_message = "cluster.services_cidr must be a valid IPv4 CIDR block."
  }

  validation {
    condition     = endswith(var.cluster.node_shape, ".Flex") && !can(regex("\\.A[0-9]+\\.", var.cluster.node_shape))
    error_message = "cluster.node_shape must be an x86 flexible shape, e.g. VM.Standard.E5.Flex."
  }

  validation {
    condition     = var.cluster.kubernetes_version == null || can(regex("^v1\\.\\d+\\.\\d+$", var.cluster.kubernetes_version))
    error_message = "cluster.kubernetes_version must include the patch version, e.g. v1.37.1."
  }

  validation {
    condition     = var.cluster.node_count >= 1
    error_message = "cluster.node_count must be at least 1."
  }
}

variable "storage" {
  description = "Object Storage bucket for published rules."
  type = object({
    create_bucket                  = optional(bool, true)
    existing_bucket_name           = optional(string)
    existing_bucket_compartment_id = optional(string)
    versioning                     = optional(bool, true)
    access_group_id                = optional(string)
    agent_access_group_id          = optional(string)
  })
  default = {}

  validation {
    condition     = var.storage.create_bucket || var.storage.existing_bucket_name != null
    error_message = "storage.existing_bucket_name is required when storage.create_bucket = false."
  }

  validation {
    condition     = !var.storage.create_bucket || var.storage.existing_bucket_name == null
    error_message = "Set storage.create_bucket = false to use an existing bucket."
  }

  validation {
    condition     = alltrue([for id in [var.storage.access_group_id, var.storage.agent_access_group_id] : id == null || can(regex("^ocid1\\.group\\.", id))])
    error_message = "storage.access_group_id and storage.agent_access_group_id must be group OCIDs."
  }
}

variable "alarm_topic_id" {
  description = "OCID of a Notifications topic for the alarms. Without it the module makes one with no subscriptions."
  type        = string
  default     = null
}

variable "logs" {
  description = "Send the container logs to OCI Logging. Set to null to keep them on the nodes only."
  type = object({
    dynamic_group_id = string
    retention_days   = optional(number, 30)
  })
  default = null

  validation {
    condition     = var.logs == null || can(regex("^ocid1\\.dynamicgroup\\.", var.logs.dynamic_group_id))
    error_message = "logs.dynamic_group_id must be a dynamic group OCID."
  }

  validation {
    condition     = var.logs == null || try(contains([30, 60, 90, 120, 150, 180], var.logs.retention_days), false)
    error_message = "logs.retention_days must be 30, 60, 90, 120, 150 or 180."
  }
}

variable "database" {
  description = "PostgreSQL for BRMS. Set to null for an Agent without BRMS."
  type = object({
    version                 = optional(string, "17")
    shape                   = optional(string, "VM.Standard.E5.Flex")
    ocpus                   = optional(number, 1)
    memory                  = optional(number, 16)
    instance_count          = optional(number, 1)
    username                = optional(string, "gorules_admin")
    backup_retention_period = optional(number, 7)
  })
  default = {}

  # A minor version here would replace the database.
  validation {
    condition     = var.database == null || try(contains(["14", "15", "16", "17", "18"], var.database.version), false)
    error_message = "database.version must be a major version from 14 to 18."
  }

  validation {
    condition     = var.database == null || try(var.database.backup_retention_period >= 1 && var.database.backup_retention_period <= 35, false)
    error_message = "database.backup_retention_period must be between 1 and 35 days."
  }

  validation {
    condition     = var.database == null || try(var.database.instance_count >= 1, false)
    error_message = "database.instance_count must be at least 1."
  }
}

variable "vault" {
  description = "Create a vault and key or use existing ones."
  type = object({
    protection_mode = optional(string, "SOFTWARE")
    vault_id        = optional(string)
    key_id          = optional(string)
  })
  default = {}

  validation {
    condition     = (var.vault.vault_id == null) == (var.vault.key_id == null)
    error_message = "vault.vault_id and vault.key_id must be set together."
  }

  validation {
    condition     = contains(["SOFTWARE", "HSM"], var.vault.protection_mode)
    error_message = "vault.protection_mode must be SOFTWARE or HSM."
  }
}

variable "brms_secrets_provider" {
  description = "How BRMS encrypts its secrets: oci-vault or env. Choose before first use."
  type        = string
  default     = "oci-vault"

  validation {
    condition     = contains(["oci-vault", "env"], var.brms_secrets_provider)
    error_message = "brms_secrets_provider must be oci-vault or env."
  }
}
