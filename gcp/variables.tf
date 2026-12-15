variable "project_id" {
  description = "Google Cloud project ID."
  type        = string
}

variable "region" {
  description = "Google Cloud region, e.g. europe-west1."
  type        = string
}

variable "project_name" {
  description = "Project name used in resource names. Lowercase letters, digits and hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", var.project_name))
    error_message = "project_name must use lowercase letters, digits and hyphens, start with a letter and not end with a hyphen."
  }

  # Service account IDs are capped at 30 characters and the longest suffix is "-agent".
  validation {
    condition     = length("${var.project_name}-${var.environment}") <= 24
    error_message = "project_name and environment together must be at most 23 characters."
  }
}

variable "environment" {
  description = "Environment name used in resource names, e.g. dev, staging, prod."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", var.environment))
    error_message = "environment must use lowercase letters, digits and hyphens, start with a letter and not end with a hyphen."
  }
}

variable "labels" {
  description = "Labels added to every resource, merged with project, environment and managed-by."
  type        = map(string)
  default     = {}
}

variable "enable_apis" {
  description = "Enable the Google Cloud APIs the module needs."
  type        = bool
  default     = true
}

variable "notification_channels" {
  description = "Cloud Monitoring notification channel IDs that receive alerts."
  type        = list(string)
  default     = []
}

variable "network" {
  description = "Network settings. The network is only created with BRMS. Set network_id and subnetwork_id to use an existing network."
  type = object({
    internal      = optional(bool, false)
    cidr          = optional(string, "10.0.0.0/24")
    network_id    = optional(string)
    subnetwork_id = optional(string)
  })
  default = {}

  validation {
    condition     = (var.network.network_id == null) == (var.network.subnetwork_id == null)
    error_message = "network.network_id and network.subnetwork_id must be set together."
  }

  validation {
    condition     = var.network.network_id == null || can(regex("^projects/${var.project_id}/global/networks/[^/]+$", var.network.network_id))
    error_message = "network.network_id must be a network in the project: projects/<project_id>/global/networks/<name>."
  }

  validation {
    condition     = var.network.subnetwork_id == null || can(regex("^projects/${var.project_id}/regions/${var.region}/subnetworks/[^/]+$", var.network.subnetwork_id))
    error_message = "network.subnetwork_id must be a subnet in the project and region: projects/<project_id>/regions/<region>/subnetworks/<name>."
  }

  validation {
    condition     = can(cidrhost(var.network.cidr, 0)) && tonumber(split("/", var.network.cidr)[1]) <= 26
    error_message = "network.cidr must be a valid range, /26 or larger."
  }

  validation {
    condition     = !var.network.internal || (try(var.brms.domain, null) == null && try(var.agent.domain, null) == null)
    error_message = "domain can't be used with network.internal. Internal services are reached on their run.app address."
  }
}

variable "storage" {
  description = "Rules bucket. Set bucket_name to use an existing bucket."
  type = object({
    versioning    = optional(bool, true)
    bucket_name   = optional(string)
    force_destroy = optional(bool, false)
  })
  default = {}
}

variable "database" {
  description = "Cloud SQL for PostgreSQL settings for BRMS."
  type = object({
    version             = optional(string, "17")
    tier                = optional(string, "db-custom-1-3840")
    disk_size_gb        = optional(number, 10)
    high_availability   = optional(bool, false)
    retained_backups    = optional(number, 7)
    deletion_protection = optional(bool, true)
    password_version    = optional(number, 1)
    auth                = optional(string, "secrets")
  })
  default = {}

  validation {
    condition     = contains(["secrets", "iam"], var.database.auth)
    error_message = "database.auth must be secrets or iam."
  }

  validation {
    condition     = var.database.auth != "iam" || length("${var.project_name}-${var.environment}-brms@${var.project_id}.iam") <= 63
    error_message = "database.auth iam needs the database user <project_name>-<environment>-brms@<project_id>.iam to be at most 63 characters."
  }

  validation {
    condition     = contains(["16", "17", "18"], var.database.version)
    error_message = "database.version must be one of: 16, 17, 18."
  }

  validation {
    condition     = var.database.disk_size_gb >= 10
    error_message = "database.disk_size_gb must be at least 10."
  }

  validation {
    condition     = var.database.retained_backups >= 1 && var.database.retained_backups <= 365
    error_message = "database.retained_backups must be between 1 and 365."
  }
}

variable "brms" {
  description = "GoRules BRMS. Set to null to skip it."
  type = object({
    license_key_secret_id = string
    image                 = optional(string, "docker.io/gorules/brms:latest")
    cpu                   = optional(number, 1)
    memory                = optional(string, "2Gi")
    min_instances         = optional(number, 1)
    max_instances         = number
    cpu_target            = optional(number, 60)
    domain                = optional(string)
    certificate_id        = optional(string)
    allowed_cidr_blocks   = optional(list(string))
    env                   = optional(list(object({ name = string, value = string })), [])
    secrets               = optional(map(string), {})
    secrets_provider      = optional(string, "env")
    kms_key_id            = optional(string)
    ai = optional(object({
      provider            = string
      model               = string
      api_key_secret_id   = optional(string)
      temperature         = optional(number, 0.4)
      max_output_tokens   = optional(number, 32000)
      thinking_level      = optional(string, "medium")
      context_window      = optional(number)
      azure_resource_name = optional(string)
      vertex_location     = optional(string)
    }))
  })
  default = null

  validation {
    condition     = var.brms == null || can(regex("^projects/[^/]+/secrets/[^/]+(/versions/[^/]+)?$", var.brms.license_key_secret_id))
    error_message = "brms.license_key_secret_id must be a Secret Manager ID: projects/<project>/secrets/<name>."
  }

  validation {
    condition     = var.brms == null || var.brms.domain != null || (var.brms.certificate_id == null && var.brms.allowed_cidr_blocks == null)
    error_message = "brms.certificate_id and brms.allowed_cidr_blocks need brms.domain."
  }

  validation {
    condition     = var.brms == null || var.brms.allowed_cidr_blocks == null || (length(var.brms.allowed_cidr_blocks) > 0 && alltrue([for cidr in var.brms.allowed_cidr_blocks : can(cidrhost(cidr, 0))]))
    error_message = "brms.allowed_cidr_blocks must be a non-empty list of CIDR ranges."
  }

  validation {
    condition     = var.brms == null || var.brms.certificate_id == null || can(regex("^projects/[^/]+/locations/global/certificates/[^/]+$", var.brms.certificate_id))
    error_message = "brms.certificate_id must be a Certificate Manager ID: projects/<project>/locations/global/certificates/<name>."
  }

  validation {
    condition     = var.brms == null || contains(["env", "gcp-kms"], var.brms.secrets_provider)
    error_message = "brms.secrets_provider must be env or gcp-kms."
  }

  validation {
    condition     = var.brms == null || var.brms.kms_key_id == null || var.brms.secrets_provider == "gcp-kms"
    error_message = "brms.kms_key_id needs brms.secrets_provider gcp-kms."
  }

  validation {
    condition     = var.brms == null || var.brms.kms_key_id == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.brms.kms_key_id))
    error_message = "brms.kms_key_id must be a Cloud KMS key ID: projects/<project>/locations/<location>/keyRings/<ring>/cryptoKeys/<key>."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || contains(["openai", "anthropic", "google", "google-vertex", "azure-openai"], var.brms.ai.provider)
    error_message = "brms.ai.provider must be one of: openai, anthropic, google, google-vertex, azure-openai."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || (var.brms.ai.provider == "google-vertex") == (var.brms.ai.api_key_secret_id == null)
    error_message = "brms.ai.api_key_secret_id is required for every provider except google-vertex, which uses the BRMS service account."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || var.brms.ai.api_key_secret_id == null || can(regex("^projects/[^/]+/secrets/[^/]+(/versions/[^/]+)?$", var.brms.ai.api_key_secret_id))
    error_message = "brms.ai.api_key_secret_id must be a Secret Manager ID: projects/<project>/secrets/<name>."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || var.brms.ai.provider != "azure-openai" || var.brms.ai.azure_resource_name != null
    error_message = "brms.ai.azure_resource_name is required for azure-openai."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || (var.brms.ai.temperature >= 0 && var.brms.ai.temperature <= 2)
    error_message = "brms.ai.temperature must be between 0 and 2."
  }

  validation {
    condition     = var.brms == null || var.brms.ai == null || contains(["high", "medium"], var.brms.ai.thinking_level)
    error_message = "brms.ai.thinking_level must be high or medium."
  }
}

variable "agent" {
  description = "GoRules Agent. Set to null to skip it."
  type = object({
    image                = optional(string, "docker.io/gorules/agent:latest")
    cpu                  = optional(number, 1)
    memory               = optional(string, "1Gi")
    min_instances        = optional(number, 1)
    max_instances        = number
    cpu_target           = optional(number, 60)
    domain               = optional(string)
    certificate_id       = optional(string)
    allowed_cidr_blocks  = optional(list(string))
    shared_load_balancer = optional(bool, false)
    env                  = optional(list(object({ name = string, value = string })), [])
    secrets              = optional(map(string), {})
  })
  default = null

  validation {
    condition     = var.agent == null || var.agent.domain != null || (var.agent.certificate_id == null && var.agent.allowed_cidr_blocks == null && !var.agent.shared_load_balancer)
    error_message = "agent.certificate_id, agent.allowed_cidr_blocks and agent.shared_load_balancer need agent.domain."
  }

  validation {
    condition     = var.agent == null || !var.agent.shared_load_balancer || var.agent.certificate_id == null
    error_message = "With agent.shared_load_balancer the certificate belongs to the stack that owns the load balancer. Set certificate_id in its attached_agents."
  }

  validation {
    condition     = var.agent == null || var.agent.allowed_cidr_blocks == null || (length(var.agent.allowed_cidr_blocks) > 0 && alltrue([for cidr in var.agent.allowed_cidr_blocks : can(cidrhost(cidr, 0))]))
    error_message = "agent.allowed_cidr_blocks must be a non-empty list of CIDR ranges."
  }

  validation {
    condition     = var.agent == null || var.agent.certificate_id == null || can(regex("^projects/[^/]+/locations/global/certificates/[^/]+$", var.agent.certificate_id))
    error_message = "agent.certificate_id must be a Certificate Manager ID: projects/<project>/locations/global/certificates/<name>."
  }
}

variable "attached_agents" {
  description = "Agents of other stacks served by this stack's load balancer, keyed by a fixed name."
  type = map(object({
    domain             = string
    backend_service_id = string
    certificate_id     = optional(string)
  }))
  default = {}

  validation {
    condition     = length(var.attached_agents) == 0 || try(var.brms.domain, null) != null || (try(var.agent.domain, null) != null && !try(var.agent.shared_load_balancer, false))
    error_message = "attached_agents needs a load balancer in this stack. Set brms.domain or agent.domain."
  }

  # Keys go into resource names next to agent and brms. Certificate names add 9 characters and stop at 63.
  validation {
    condition = alltrue([
      for name in keys(var.attached_agents) :
      can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", name)) && !contains(["agent", "brms"], name) && length("${var.project_name}-${var.environment}-${name}") <= 54
    ])
    error_message = "attached_agents keys must use lowercase letters, digits and hyphens and can't be agent or brms. <project_name>-<environment>-<key> must be at most 54 characters."
  }

  validation {
    condition     = alltrue([for agent in values(var.attached_agents) : can(regex("^projects/${var.project_id}/global/backendServices/[^/]+$", agent.backend_service_id))])
    error_message = "attached_agents backend_service_id must be a backend service in the project: projects/<project_id>/global/backendServices/<name>."
  }

  validation {
    condition     = alltrue([for agent in values(var.attached_agents) : agent.certificate_id == null || can(regex("^projects/[^/]+/locations/global/certificates/[^/]+$", agent.certificate_id))])
    error_message = "attached_agents certificate_id must be a Certificate Manager ID: projects/<project>/locations/global/certificates/<name>."
  }

  validation {
    condition = length(distinct(concat(
      [for agent in values(var.attached_agents) : agent.domain],
      compact([try(var.brms.domain, null), try(var.agent.domain, null)])
    ))) == length(var.attached_agents) + length(compact([try(var.brms.domain, null), try(var.agent.domain, null)]))
    error_message = "attached_agents domains must be unique and differ from brms.domain and agent.domain."
  }
}
