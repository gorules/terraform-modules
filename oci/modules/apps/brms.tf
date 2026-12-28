locals {
  brms_ai = try(var.brms.ai, null)

  brms_values = var.brms == null ? null : {
    serviceAccountName = var.platform.brms.service_account
    podAnnotations     = { "gorules.io/secrets-revision" = tostring(var.secrets_revision) }
    affinity           = local.affinity["brms"]
    podSecurityContext = local.pod_security_context
    securityContext = {
      allowPrivilegeEscalation = false
      capabilities             = { drop = ["ALL"] }
    }

    brms = {
      appUrl         = local.brms_url
      existingSecret = kubernetes_secret_v1.brms[0].metadata[0].name
      http           = { port = 8080 }
      image          = local.images["brms"]

      postgres = {
        host                = var.platform.brms.database_host
        port                = 5432
        database            = "postgres"
        username            = var.platform.brms.database_username
        rejectUnauthorized  = true
        credentialsProvider = "oci-vault"
        ociVaultSecretId    = var.platform.brms.password_secret_id
      }

      secrets = var.platform.brms.secrets_provider == "env" ? { provider = "env" } : {
        provider               = "oci-vault"
        ociVaultCryptoEndpoint = var.platform.brms.crypto_endpoint
        ociVaultKeyId          = var.platform.brms.key_id
      }

      # Strings, because the chart prints large numbers in exponent form.
      llm = local.brms_ai == null ? {} : {
        for key, value in {
          provider          = local.brms_ai.provider
          model             = local.brms_ai.model
          temperature       = tostring(local.brms_ai.temperature)
          contextWindow     = try(tostring(local.brms_ai.context_window), null)
          maxOutputTokens   = tostring(local.brms_ai.max_output_tokens)
          thinkingLevel     = local.brms_ai.thinking_level
          azureResourceName = local.brms_ai.azure_resource_name
        } : key => value if value != null
      }
    }

    # No CPU limit, so a busy pod can use what the node has left.
    resources = {
      requests = { cpu = var.brms.cpu, memory = var.brms.memory }
      limits   = { cpu = null, memory = var.brms.memory }
    }

    autoscaling = {
      enabled                        = true
      minReplicas                    = var.brms.min_count
      maxReplicas                    = var.brms.max_count
      targetCPUUtilizationPercentage = var.brms.cpu_target
    }
  }

  # Lists in Helm values replace each other, so the extra variables are joined here.
  brms_extra_env = var.brms == null ? null : {
    brms = {
      extraEnv = concat(
        [
          { name = "COOKIE_SECURE", value = "true" },
          { name = "AWS_ACCESS_KEY_ID", valueFrom = { secretKeyRef = { name = "gorules-brms", key = "AWS_ACCESS_KEY_ID" } } },
          { name = "AWS_SECRET_ACCESS_KEY", valueFrom = { secretKeyRef = { name = "gorules-brms", key = "AWS_SECRET_ACCESS_KEY" } } },
        ],
        try(var.brms.helm_values.brms.extraEnv, [])
      )
    }
  }
}

# OCI identifies BRMS by this account when it reads the database password and uses the key.
resource "kubernetes_service_account_v1" "brms" {
  count = var.brms != null ? 1 : 0

  metadata {
    name      = var.platform.brms.service_account
    namespace = local.namespace
  }
}

# The Agent chart brings its own.
resource "kubernetes_pod_disruption_budget_v1" "brms" {
  count = var.brms != null ? 1 : 0

  metadata {
    name      = "gorules-brms"
    namespace = local.namespace
  }

  spec {
    max_unavailable = "1"

    selector {
      match_labels = local.selectors["brms"]
    }
  }
}

resource "helm_release" "brms" {
  count = var.brms != null ? 1 : 0

  name            = "brms"
  namespace       = local.namespace
  repository      = "oci://registry-1.docker.io/gorulescharts"
  chart           = "gorules-brms"
  version         = var.brms.chart_version
  timeout         = 600
  upgrade_install = true

  values = concat(
    [yamlencode(local.brms_values)],
    var.brms.helm_values == null ? [] : [yamlencode(var.brms.helm_values)],
    [yamlencode(local.brms_extra_env)]
  )

  depends_on = [kubernetes_service_account_v1.brms]
}
