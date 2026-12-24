variable "oci_profile" {
  description = "Profile in ~/.oci/config."
  type        = string
  default     = "DEFAULT"
}

variable "brms_domain" {
  description = "Domain of BRMS."
  type        = string
}

variable "brms_certificate_file" {
  description = "PEM file with the certificate for the domain, followed by its intermediates."
  type        = string
}

variable "brms_private_key_file" {
  description = "PEM file with the private key of the certificate."
  type        = string
  ephemeral   = true
}

variable "brms_allowed_cidr_blocks" {
  description = "Client ranges allowed to reach BRMS."
  type        = list(string)
}

variable "agent_allowed_cidr_blocks" {
  description = "Client ranges allowed to reach the Agent."
  type        = list(string)
}

variable "secrets" {
  description = "License key, storage access key and other secrets of the apps module. Set it with TF_VAR_secrets."
  type        = any
  ephemeral   = true
}

variable "secrets_revision" {
  description = "Raise it after adding or changing a value in secrets."
  type        = number
  default     = 1
}
