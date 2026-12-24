resource "helm_release" "agent" {
  count = var.agent != null ? 1 : 0

  name            = "agent"
  namespace       = local.namespace
  repository      = "oci://registry-1.docker.io/gorulescharts"
  chart           = "gorules-agent"
  version         = var.agent.chart_version
  timeout         = 600
  upgrade_install = true

  values = [yamlencode({
    image          = local.images["agent"]
    podAnnotations = { "gorules.io/secrets-revision" = tostring(var.secrets_revision) }

    affinity = local.affinity["agent"]

    provider = {
      type           = "S3"
      bucket         = var.platform.bucket_name
      region         = var.platform.region
      endpoint       = var.platform.storage_endpoint
      forcePathStyle = true
    }

    env     = var.agent.env
    envFrom = [{ secretRef = { name = kubernetes_secret_v1.agent[0].metadata[0].name } }]

    resources = {
      requests = { cpu = var.agent.cpu, memory = var.agent.memory }
      limits   = { memory = var.agent.memory }
    }

    autoscaling = {
      enabled                        = true
      minReplicas                    = var.agent.min_count
      maxReplicas                    = var.agent.max_count
      targetCPUUtilizationPercentage = var.agent.cpu_target
    }
  })]
}
