locals {
  name_prefix = "${var.project_name}-${var.environment}"

  tags = merge(
    {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    },
    var.tags
  )

  create_vcn      = var.vcn.create
  create_bucket   = var.storage.create_bucket
  create_database = var.database != null
}

# Policy and topic names are unique in the tenancy and a deleted Vault secret keeps its name for 30 days.
resource "random_id" "suffix" {
  byte_length = 4
}
