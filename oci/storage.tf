locals {
  bucket_name           = local.create_bucket ? oci_objectstorage_bucket.main[0].name : var.storage.existing_bucket_name
  bucket_compartment_id = coalesce(var.storage.existing_bucket_compartment_id, var.compartment_id)

  storage_groups = { for verb, id in { manage = var.storage.access_group_id, read = var.storage.agent_access_group_id } : verb => id if id != null }
}

data "oci_objectstorage_namespace" "main" {
  compartment_id = var.compartment_id
}

resource "oci_objectstorage_bucket" "main" {
  count = local.create_bucket ? 1 : 0

  compartment_id = var.compartment_id
  namespace      = data.oci_objectstorage_namespace.main.namespace
  name           = "${local.name_prefix}-rules"
  access_type    = "NoPublicAccess"
  versioning     = var.storage.versioning ? "Enabled" : "Disabled"
  freeform_tags  = local.tags
}

# BRMS and the Agent use the access keys of users in these groups.
resource "oci_identity_policy" "storage" {
  count    = length(local.storage_groups) > 0 ? 1 : 0
  provider = oci.home

  compartment_id = local.bucket_compartment_id
  name           = "${local.name_prefix}-storage-${random_id.suffix.hex}"
  description    = "Access to the GoRules rules bucket"
  freeform_tags  = local.tags

  statements = flatten([
    for verb, group_id in local.storage_groups : [
      "Allow group id ${group_id} to read buckets in compartment id ${local.bucket_compartment_id} where target.bucket.name='${local.bucket_name}'",
      "Allow group id ${group_id} to ${verb} objects in compartment id ${local.bucket_compartment_id} where target.bucket.name='${local.bucket_name}'",
    ]
  ])
}
