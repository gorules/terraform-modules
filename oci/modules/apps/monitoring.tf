# The load balancers are named after the UID of their Service.
data "oci_load_balancer_load_balancers" "main" {
  for_each = local.services

  compartment_id = var.platform.compartment_id
  display_name   = kubernetes_service_v1.main[each.key].metadata[0].uid
  state          = "ACTIVE"
}

locals {
  # A load balancer deleted by hand must not block the next plan or destroy.
  load_balancer_ids = { for name, lbs in data.oci_load_balancer_load_balancers.main : name => try(one(lbs.load_balancers).id, "missing") }

  alarms = merge([
    for name, id in local.load_balancer_ids : {
      # HttpResponses5xx leaves out 502 and 504. Those from the load balancer itself only show on the listener.
      "${name}-lb-5xx" = "(${join(" + ", [
        for metric in ["HttpResponses5xx", "HttpResponses502", "HttpResponses504"] :
        "${metric}[1m]{resourceId = \"${id}\", listenerName =~ \"*\"}.grouping().sum()"
      ])}) > 10"
      "${name}-unhealthy-backends" = "UnHealthyBackendServers[1m]{resourceId = \"${id}\"}.grouping().max() > 0"
    }
  ]...)
}

resource "oci_monitoring_alarm" "main" {
  for_each = toset(flatten([for name in keys(local.services) : ["${name}-lb-5xx", "${name}-unhealthy-backends"]]))

  compartment_id        = var.platform.compartment_id
  metric_compartment_id = var.platform.compartment_id
  display_name          = "${var.platform.name_prefix}-${each.value}"
  namespace             = "oci_lbaas"
  query                 = local.alarms[each.value]
  pending_duration      = "PT2M"
  severity              = "CRITICAL"
  is_enabled            = true
  destinations          = [var.platform.alarm_topic_id]
  freeform_tags         = var.platform.tags
}
