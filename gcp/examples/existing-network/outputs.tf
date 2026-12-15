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
