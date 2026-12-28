locals {
  namespace = kubernetes_namespace_v1.main.metadata[0].name

  # Labels both charts put on their pods.
  selectors = {
    brms  = { "app.kubernetes.io/name" = "gorules-brms", "app.kubernetes.io/instance" = "brms" }
    agent = { "app.kubernetes.io/name" = "gorules-agent", "app.kubernetes.io/instance" = "agent" }
  }

  # Pods of one app prefer different nodes, so that replacing a node does not stop all of them.
  affinity = {
    for name, labels in local.selectors : name => {
      podAntiAffinity = {
        preferredDuringSchedulingIgnoredDuringExecution = [{
          weight = 100
          podAffinityTerm = {
            topologyKey   = "kubernetes.io/hostname"
            labelSelector = { matchLabels = labels }
          }
        }]
      }
    }
  }

  # Splits at the last colon, so registries with a port and image digests work.
  images = {
    for name, app in { brms = var.brms, agent = var.agent } : name => regex("^(?P<repository>.+):(?P<tag>[^/:]+)$", app.image)
    if app != null
  }

  pod_security_context = {
    runAsNonRoot   = true
    runAsUser      = 65532
    runAsGroup     = 65532
    fsGroup        = 65532
    seccompProfile = { type = "RuntimeDefault" }
  }

  brms_url  = var.brms == null ? null : "https://${var.brms.domain}"
  agent_url = var.agent == null ? null : try("${local.services["agent"].port == 443 ? "https" : "http"}://${coalesce(var.agent.domain, local.lb_ips["agent"])}", null)
}

resource "kubernetes_namespace_v1" "main" {
  metadata {
    name = var.platform.kubernetes_namespace

    # Also keeps pods off the host network, which the metadata block on the nodes does not cover.
    labels = {
      "pod-security.kubernetes.io/enforce" = "restricted"
    }
  }
}
