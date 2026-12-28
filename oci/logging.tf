resource "oci_logging_log_group" "main" {
  count = var.logs != null ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = local.name_prefix
  freeform_tags  = local.tags
}

resource "oci_logging_log" "containers" {
  count = var.logs != null ? 1 : 0

  log_group_id       = oci_logging_log_group.main[0].id
  display_name       = "containers"
  log_type           = "CUSTOM"
  retention_duration = var.logs.retention_days
  freeform_tags      = local.tags
}

# The Oracle Cloud Agent on the nodes signs in as the dynamic group.
resource "oci_identity_policy" "logs" {
  count    = var.logs != null ? 1 : 0
  provider = oci.home

  compartment_id = var.compartment_id
  name           = "${local.name_prefix}-logs-${random_id.suffix.hex}"
  description    = "The nodes write the container logs"
  freeform_tags  = local.tags

  # The agent fetches its configuration without a log group, so that right cannot carry the condition.
  statements = [
    "Allow dynamic-group id ${var.logs.dynamic_group_id} to {UNIFIED_AGENT_CONFIG_GENERATE} in compartment id ${var.compartment_id}",
    "Allow dynamic-group id ${var.logs.dynamic_group_id} to {LOG_CONTENT_PUSH} in compartment id ${var.compartment_id} where target.loggroup.id='${oci_logging_log_group.main[0].id}'",
  ]
}

resource "oci_logging_unified_agent_configuration" "containers" {
  count = var.logs != null ? 1 : 0

  compartment_id = var.compartment_id
  display_name   = "${local.name_prefix}-containers"
  description    = "Container logs of BRMS and the Agent"
  is_enabled     = true
  freeform_tags  = local.tags

  group_association {
    group_list = [var.logs.dynamic_group_id]
  }

  service_configuration {
    configuration_type = "LOGGING"

    destination {
      log_object_id = oci_logging_log.containers[0].id
    }

    sources {
      source_type = "LOG_TAIL"
      name        = "containers"
      paths       = ["/var/log/containers/*_${local.kubernetes_namespace}_*.log"]

      advanced_options {
        is_read_from_head = true
      }

      parser {
        parser_type = "CRI"
      }
    }
  }

  depends_on = [oci_identity_policy.logs]
}
