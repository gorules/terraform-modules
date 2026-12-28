variable "platform" {
  description = "The platform output of the infrastructure step."
  type = object({
    name_prefix          = string
    compartment_id       = string
    region               = string
    tags                 = map(string)
    vcn_id               = string
    lb_subnet_id         = string
    lb_nsg_id            = string
    alarm_topic_id       = string
    kubernetes_namespace = string
    bucket_name          = string
    storage_endpoint     = string
    brms = optional(object({
      service_account    = string
      database_host      = string
      database_username  = string
      database_ca        = string
      password_secret_id = string
      secrets_provider   = string
      crypto_endpoint    = string
      key_id             = string
    }))
  })
}

variable "brms" {
  description = "BRMS settings. Set to null to disable. Needs a database in the infrastructure step."
  type = object({
    image               = optional(string, "docker.io/gorules/brms:nonroot")
    cpu                 = optional(string, "500m")
    memory              = optional(string, "1Gi")
    min_count           = optional(number, 1)
    max_count           = number
    cpu_target          = optional(number, 60)
    domain              = string
    dns_zone_id         = optional(string)
    certificate         = optional(string)
    certificate_id      = optional(string)
    allowed_cidr_blocks = list(string)
    lb_internal         = optional(bool, false)
    lb_http_only        = optional(bool, false)
    lb_idle_timeout     = optional(number, 60)
    lb_max_mbps         = optional(number, 100)
    helm_values         = optional(any)
    chart_version       = optional(string, "1.20.0")
    ai = optional(object({
      provider            = string
      model               = string
      temperature         = optional(number, 0.4)
      context_window      = optional(number)
      max_output_tokens   = optional(number, 32000)
      thinking_level      = optional(string, "medium")
      azure_resource_name = optional(string)
    }))
  })
  default = null

  validation {
    condition     = var.brms == null || var.platform.brms != null
    error_message = "BRMS needs the database of the infrastructure step."
  }

  validation {
    condition     = var.brms == null || (var.brms.min_count >= 1 && var.brms.min_count <= var.brms.max_count)
    error_message = "brms.min_count must be at least 1 and at most max_count."
  }

  validation {
    condition     = var.brms == null || (var.brms.cpu_target >= 1 && var.brms.cpu_target <= 100)
    error_message = "brms.cpu_target must be between 1 and 100."
  }

  validation {
    condition     = var.brms == null || (length(var.brms.allowed_cidr_blocks) > 0 && alltrue([for c in var.brms.allowed_cidr_blocks : can(cidrnetmask(c))]))
    error_message = "brms.allowed_cidr_blocks must contain at least one valid IPv4 CIDR block."
  }

  validation {
    condition     = var.brms == null || can(regex(":[^/:]+$", var.brms.image))
    error_message = "brms.image must be a full image name with a tag or digest, e.g. docker.io/gorules/brms:nonroot."
  }

  validation {
    condition     = var.brms == null || length([for c in [try(var.brms.certificate, null), try(var.brms.certificate_id, null)] : c if c != null]) == (try(var.brms.lb_http_only, false) ? 0 : 1)
    error_message = "BRMS needs HTTPS. Set one of brms.certificate and brms.certificate_id, or brms.lb_http_only = true when something in front of it terminates TLS."
  }

  validation {
    condition     = var.brms == null || !var.brms.lb_http_only || var.brms.lb_internal
    error_message = "brms.lb_http_only requires brms.lb_internal = true. Something in front of it must terminate TLS."
  }

  validation {
    condition     = try(var.brms.ai, null) == null || contains(["openai", "anthropic", "google", "azure-openai"], try(var.brms.ai.provider, ""))
    error_message = "brms.ai.provider must be one of: openai, anthropic, google, azure-openai."
  }

  validation {
    condition     = try(var.brms.ai.provider, null) != "azure-openai" || try(var.brms.ai.azure_resource_name, null) != null
    error_message = "brms.ai.azure_resource_name is required when ai.provider is azure-openai."
  }

  validation {
    condition     = var.brms == null || can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.brms.domain))
    error_message = "brms.domain must be a domain name without https://, e.g. brms.example.com."
  }

  validation {
    condition     = try(var.brms.certificate, null) == null || strcontains(var.brms.certificate, "-----BEGIN CERTIFICATE-----")
    error_message = "brms.certificate must be the PEM text of the certificate, e.g. file(\"brms.crt\")."
  }

  validation {
    condition     = try(var.brms.certificate_id, null) == null || can(regex("^ocid1\\.certificate\\.", var.brms.certificate_id))
    error_message = "brms.certificate_id must be the OCID of a certificate in OCI Certificates."
  }

  validation {
    condition     = try(var.brms.dns_zone_id, null) == null || can(regex("^ocid1\\.dns-zone\\.", var.brms.dns_zone_id))
    error_message = "brms.dns_zone_id must be the OCID of a DNS zone."
  }

  validation {
    condition     = var.brms == null || (var.brms.lb_idle_timeout >= 1 && var.brms.lb_idle_timeout <= 7200)
    error_message = "brms.lb_idle_timeout must be between 1 and 7200 seconds."
  }

  validation {
    condition     = var.brms == null || (var.brms.lb_max_mbps >= 10 && var.brms.lb_max_mbps <= 8000)
    error_message = "brms.lb_max_mbps must be between 10 and 8000."
  }

  validation {
    condition     = try(var.brms.ai, null) == null || try(var.brms.ai.temperature >= 0 && var.brms.ai.temperature <= 2, false)
    error_message = "brms.ai.temperature must be between 0 and 2."
  }

  validation {
    condition     = try(var.brms.ai, null) == null || contains(["high", "medium"], try(var.brms.ai.thinking_level, ""))
    error_message = "brms.ai.thinking_level must be one of: high, medium."
  }

  validation {
    condition     = alltrue([for n in [try(var.brms.ai.max_output_tokens, null), try(var.brms.ai.context_window, null)] : n == null || try(n > 0, false)])
    error_message = "brms.ai.max_output_tokens and brms.ai.context_window must be greater than 0."
  }
}

variable "agent" {
  description = "Agent settings. Set to null to disable."
  type = object({
    image               = optional(string, "docker.io/gorules/agent:latest")
    cpu                 = optional(string, "500m")
    memory              = optional(string, "512Mi")
    min_count           = optional(number, 1)
    max_count           = number
    cpu_target          = optional(number, 60)
    domain              = optional(string)
    dns_zone_id         = optional(string)
    certificate         = optional(string)
    certificate_id      = optional(string)
    allowed_cidr_blocks = list(string)
    lb_internal         = optional(bool, false)
    lb_idle_timeout     = optional(number, 60)
    lb_max_mbps         = optional(number, 100)
    env                 = optional(list(object({ name = string, value = string })), [])
    chart_version       = optional(string, "1.0.0")
  })
  default = null

  validation {
    condition     = var.agent == null || (var.agent.min_count >= 1 && var.agent.min_count <= var.agent.max_count)
    error_message = "agent.min_count must be at least 1 and at most max_count."
  }

  validation {
    condition     = var.agent == null || (var.agent.cpu_target >= 1 && var.agent.cpu_target <= 100)
    error_message = "agent.cpu_target must be between 1 and 100."
  }

  validation {
    condition     = var.agent == null || (length(var.agent.allowed_cidr_blocks) > 0 && alltrue([for c in var.agent.allowed_cidr_blocks : can(cidrnetmask(c))]))
    error_message = "agent.allowed_cidr_blocks must contain at least one valid IPv4 CIDR block."
  }

  validation {
    condition     = var.agent == null || try(var.agent.domain, null) != null || alltrue([for v in [try(var.agent.certificate, null), try(var.agent.certificate_id, null), try(var.agent.dns_zone_id, null)] : v == null])
    error_message = "agent.certificate, agent.certificate_id and agent.dns_zone_id need agent.domain."
  }

  validation {
    condition     = try(var.agent.certificate, null) == null || try(var.agent.certificate_id, null) == null
    error_message = "Set only one of agent.certificate and agent.certificate_id."
  }

  validation {
    condition     = var.agent == null || can(regex(":[^/:]+$", var.agent.image))
    error_message = "agent.image must be a full image name with a tag or digest, e.g. docker.io/gorules/agent:2.0.4."
  }

  validation {
    condition     = var.agent == null || try(var.agent.domain, null) == null || can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.agent.domain))
    error_message = "agent.domain must be a domain name without https://, e.g. agent.example.com."
  }

  validation {
    condition     = try(var.agent.certificate, null) == null || strcontains(var.agent.certificate, "-----BEGIN CERTIFICATE-----")
    error_message = "agent.certificate must be the PEM text of the certificate, e.g. file(\"agent.crt\")."
  }

  validation {
    condition     = try(var.agent.certificate_id, null) == null || can(regex("^ocid1\\.certificate\\.", var.agent.certificate_id))
    error_message = "agent.certificate_id must be the OCID of a certificate in OCI Certificates."
  }

  validation {
    condition     = try(var.agent.dns_zone_id, null) == null || can(regex("^ocid1\\.dns-zone\\.", var.agent.dns_zone_id))
    error_message = "agent.dns_zone_id must be the OCID of a DNS zone."
  }

  validation {
    condition     = var.agent == null || (var.agent.lb_idle_timeout >= 1 && var.agent.lb_idle_timeout <= 7200)
    error_message = "agent.lb_idle_timeout must be between 1 and 7200 seconds."
  }

  validation {
    condition     = var.agent == null || (var.agent.lb_max_mbps >= 10 && var.agent.lb_max_mbps <= 8000)
    error_message = "agent.lb_max_mbps must be between 10 and 8000."
  }

  validation {
    condition     = try(var.agent.domain, null) == null || try(var.agent.certificate, null) != null || try(var.agent.certificate_id, null) != null || try(var.agent.lb_internal, false)
    error_message = "agent.domain needs agent.certificate or agent.certificate_id, or agent.lb_internal = true for plain HTTP inside your network."
  }
}

variable "secrets" {
  description = "Secret values. They are not stored in the Terraform state."
  type = object({
    storage_access_key_id     = string
    storage_secret_access_key = string
    license_key               = optional(string)
    ai_api_key                = optional(string)
    master_key                = optional(string)
    brms_private_key          = optional(string)
    agent_private_key         = optional(string)
    brms                      = optional(map(string), {})
    agent                     = optional(map(string), {})
  })
  ephemeral = true
  nullable  = false

  validation {
    condition     = length(var.secrets.storage_access_key_id) > 0 && length(var.secrets.storage_secret_access_key) > 0
    error_message = "secrets.storage_access_key_id and secrets.storage_secret_access_key must not be empty."
  }

  validation {
    condition     = alltrue([for key in keys(var.secrets.brms) : can(regex("^[a-z0-9-]+$", key))])
    error_message = "secrets.brms takes the key names of the BRMS chart, e.g. smtp-password."
  }

  validation {
    condition     = var.brms == null || try(length(var.secrets.license_key) > 0, false)
    error_message = "secrets.license_key is required for BRMS."
  }

  validation {
    condition     = try(var.brms.ai, null) == null || var.secrets.ai_api_key != null
    error_message = "secrets.ai_api_key is required when brms.ai is set."
  }

  validation {
    condition     = var.brms == null || try(var.platform.brms.secrets_provider, null) != "env" || try(length(var.secrets.master_key) >= 32, false)
    error_message = "secrets.master_key with at least 32 characters is required with the env secrets provider."
  }

  validation {
    condition     = try(var.brms.certificate, null) == null || var.secrets.brms_private_key != null
    error_message = "secrets.brms_private_key is required with brms.certificate."
  }

  validation {
    condition     = try(var.agent.certificate, null) == null || var.secrets.agent_private_key != null
    error_message = "secrets.agent_private_key is required with agent.certificate."
  }
}

variable "secrets_revision" {
  description = "Raise it after adding or changing a value in secrets. It writes the values and restarts the pods."
  type        = number
  default     = 1
}
