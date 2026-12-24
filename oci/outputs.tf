locals {
  kubernetes = yamldecode(data.oci_containerengine_cluster_kube_config.main.content).clusters[0].cluster
}

output "platform" {
  description = "Input for the apps step."
  value = {
    name_prefix          = local.name_prefix
    compartment_id       = var.compartment_id
    region               = var.region
    tags                 = local.tags
    vcn_id               = local.vcn_id
    lb_subnet_id         = local.lb_subnet_id
    lb_nsg_id            = oci_core_network_security_group.main["lb"].id
    alarm_topic_id       = local.alarm_topic_id
    kubernetes_namespace = local.kubernetes_namespace
    bucket_name          = local.bucket_name
    storage_endpoint     = "https://${data.oci_objectstorage_namespace.main.namespace}.compat.objectstorage.${var.region}.oci.customer-oci.com"

    brms = local.create_database ? {
      service_account    = local.brms_service_account
      database_host      = data.oci_psql_db_system_connection_detail.main[0].primary_db_endpoint[0].fqdn
      database_username  = var.database.username
      database_ca        = data.oci_psql_db_system_connection_detail.main[0].ca_certificate
      password_secret_id = oci_vault_secret.database_password[0].id
      secrets_provider   = var.brms_secrets_provider
      crypto_endpoint    = local.crypto_endpoint
      key_id             = local.key_id
    } : null
  }

  depends_on = [oci_containerengine_addon.metrics_server, oci_identity_policy.brms, oci_identity_policy.storage]
}

output "cluster" {
  description = "Settings for the kubernetes and helm providers of the apps step."
  value = {
    id             = oci_containerengine_cluster.main.id
    region         = var.region
    host           = local.kubernetes.server
    ca_certificate = base64decode(local.kubernetes["certificate-authority-data"])
  }
}

output "bucket_name" {
  description = "Bucket that holds the published rules."
  value       = local.bucket_name
}

output "storage_endpoint" {
  description = "S3 compatible endpoint of Object Storage, for the deployment target in BRMS."
  value       = "https://${data.oci_objectstorage_namespace.main.namespace}.compat.objectstorage.${var.region}.oci.customer-oci.com"
}

output "vcn_id" {
  description = "OCID of the VCN."
  value       = local.vcn_id
}

output "alarm_topic_id" {
  description = "OCID of the topic that gets the alarms."
  value       = local.alarm_topic_id
}
