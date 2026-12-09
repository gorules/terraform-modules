locals {
  alert_filter = "resource.type = \"cloud_run_revision\" AND resource.labels.service_name = \"${var.name}\" AND resource.labels.location = \"${var.region}\""

  alerts = {
    cpu-high = {
      description = "Average CPU above 80% for 5 minutes"
      filter      = "metric.type = \"run.googleapis.com/container/cpu/utilizations\""
      aligner     = "ALIGN_DELTA"
      reducer     = "REDUCE_MEAN"
      period      = "60s"
      duration    = "300s"
      threshold   = 0.8
    }
    memory-high = {
      description = "Average memory above 80% for 5 minutes"
      filter      = "metric.type = \"run.googleapis.com/container/memory/utilizations\""
      aligner     = "ALIGN_DELTA"
      reducer     = "REDUCE_MEAN"
      period      = "60s"
      duration    = "300s"
      threshold   = 0.8
    }
    "5xx" = {
      description = "More than 50 server errors in 5 minutes"
      filter      = "metric.type = \"run.googleapis.com/request_count\" AND metric.labels.response_code_class = \"5xx\""
      aligner     = "ALIGN_SUM"
      reducer     = "REDUCE_SUM"
      period      = "300s"
      duration    = "0s"
      threshold   = 50
    }
    # Three failed attempts in a row restart the instance or take it out of rotation.
    unhealthy = {
      description = "Health checks failed 3 or more times in 5 minutes"
      filter      = "metric.type = \"run.googleapis.com/container/completed_probe_attempt_count\" AND metric.labels.is_healthy = false AND metric.labels.probe_type != \"STARTUP\""
      aligner     = "ALIGN_SUM"
      reducer     = "REDUCE_SUM"
      period      = "300s"
      duration    = "0s"
      threshold   = 2
    }
  }
}

resource "google_monitoring_alert_policy" "main" {
  for_each = local.alerts

  project               = var.project_id
  display_name          = "${var.name}-${each.key}"
  combiner              = "OR"
  notification_channels = var.notification_channels
  user_labels           = var.labels

  conditions {
    display_name = each.value.description

    condition_threshold {
      filter          = "${each.value.filter} AND ${local.alert_filter}"
      comparison      = "COMPARISON_GT"
      threshold_value = each.value.threshold
      duration        = each.value.duration

      aggregations {
        alignment_period     = each.value.period
        per_series_aligner   = each.value.aligner
        cross_series_reducer = each.value.reducer
        group_by_fields      = ["resource.labels.service_name"]
      }
    }
  }
}
