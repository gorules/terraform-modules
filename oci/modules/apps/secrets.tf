# Kept in the state on purpose. A new hash secret would invalidate every access token.
resource "random_password" "brms" {
  for_each = var.brms != null ? toset(["cookie-secret", "hash-secret"]) : []

  length  = 64
  special = false

  lifecycle {
    ignore_changes = all
  }
}

# The supplied values never reach the state. They are written when secrets_revision changes.
resource "kubernetes_secret_v1" "brms" {
  count = var.brms != null ? 1 : 0

  metadata {
    name      = "gorules-brms"
    namespace = local.namespace
  }

  data_wo = { for key, value in merge(
    { for key, password in random_password.brms : key => password.result },
    {
      license-key           = var.secrets.license_key
      llm-api-key           = var.secrets.ai_api_key
      secrets-master-key    = var.secrets.master_key
      postgres-ssl-ca       = base64encode(var.platform.brms.database_ca)
      AWS_ACCESS_KEY_ID     = var.secrets.storage_access_key_id
      AWS_SECRET_ACCESS_KEY = var.secrets.storage_secret_access_key
    },
    var.secrets.brms
  ) : key => value if value != null }
  data_wo_revision = var.secrets_revision
}

resource "kubernetes_secret_v1" "agent" {
  count = var.agent != null ? 1 : 0

  metadata {
    name      = "gorules-agent"
    namespace = local.namespace
  }

  data_wo = merge(
    {
      AWS_ACCESS_KEY_ID     = var.secrets.storage_access_key_id
      AWS_SECRET_ACCESS_KEY = var.secrets.storage_secret_access_key
    },
    var.secrets.agent
  )
  data_wo_revision = var.secrets_revision
}

resource "kubernetes_secret_v1" "tls" {
  for_each = local.tls_services

  metadata {
    name      = local.tls_secret_names[each.key]
    namespace = local.namespace
  }

  type = "kubernetes.io/tls"
  data_wo = {
    "tls.crt" = each.value.certificate
    "tls.key" = each.key == "brms" ? var.secrets.brms_private_key : var.secrets.agent_private_key
  }
  data_wo_revision = var.secrets_revision

  lifecycle {
    create_before_destroy = true
  }
}
