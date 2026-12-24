output "platform" {
  description = "Input for the apps step."
  value       = module.gorules.platform
}

output "cluster" {
  description = "Settings for the kubernetes and helm providers of the apps step."
  value       = module.gorules.cluster
}

output "bucket_name" {
  description = "Bucket that holds the published rules."
  value       = module.gorules.bucket_name
}

output "storage_endpoint" {
  description = "S3 compatible endpoint of Object Storage."
  value       = module.gorules.storage_endpoint
}

output "vcn_id" {
  description = "OCID of the VCN."
  value       = module.gorules.vcn_id
}

output "alarm_topic_id" {
  description = "OCID of the topic that gets the alarms."
  value       = module.gorules.alarm_topic_id
}
