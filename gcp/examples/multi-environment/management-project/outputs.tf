output "brms_url" {
  description = "HTTPS address of BRMS."
  value       = module.gorules.brms_url
}

output "agent_url" {
  description = "HTTPS address of the Agent."
  value       = module.gorules.agent_url
}

output "bucket_name" {
  description = "Bucket that holds the published rules."
  value       = module.gorules.bucket_name
}

output "brms_service_account_email" {
  description = "Service account BRMS runs as. The other projects give it access to their buckets."
  value       = module.gorules.brms_service_account_email
}
