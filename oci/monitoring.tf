locals {
  alarm_topic_id = var.alarm_topic_id != null ? var.alarm_topic_id : oci_ons_notification_topic.alarms[0].id

  # Node names carry the last 10 characters of the cluster and node pool OCIDs.
  node_name_pattern = "oke-c${substr(oci_containerengine_cluster.main.id, -10, -1)}-n${substr(oci_containerengine_node_pool.main.id, -10, -1)}-*"

  alarms = merge(
    {
      nodes-cpu-high = {
        namespace = "oci_computeagent"
        query     = "CpuUtilization[1m]{resourceDisplayName =~ \"${local.node_name_pattern}\"}.grouping().mean() > 80"
        pending   = "PT3M"
      }
      nodes-memory-high = {
        namespace = "oci_computeagent"
        query     = "MemoryUtilization[1m]{resourceDisplayName =~ \"${local.node_name_pattern}\"}.grouping().mean() > 80"
        pending   = "PT3M"
      }
    },
    local.create_database ? {
      database-cpu-high = {
        namespace = "oci_postgresql"
        query     = "CpuUtilization[5m]{resourceId = \"${oci_psql_db_system.main[0].id}\"}.grouping().mean() > 80"
        pending   = "PT1M"
      }
    } : {}
  )
}

# An alarm needs a topic. This one has no subscriptions.
resource "oci_ons_notification_topic" "alarms" {
  count = var.alarm_topic_id == null ? 1 : 0

  compartment_id = var.compartment_id
  name           = "${local.name_prefix}-alarms-${random_id.suffix.hex}"
  freeform_tags  = local.tags
}

resource "oci_monitoring_alarm" "main" {
  for_each = local.alarms

  compartment_id        = var.compartment_id
  metric_compartment_id = var.compartment_id
  display_name          = "${local.name_prefix}-${each.key}"
  namespace             = each.value.namespace
  query                 = each.value.query
  pending_duration      = each.value.pending
  severity              = "CRITICAL"
  is_enabled            = true
  destinations          = [local.alarm_topic_id]
  freeform_tags         = local.tags
}
