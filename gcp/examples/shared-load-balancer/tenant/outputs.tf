output "agent_url" {
  description = "HTTPS address of the Agent."
  value       = module.gorules.agent_url
}

output "agent_backend_service_id" {
  description = "Add it to attached_agents of the owner."
  value       = module.gorules.agent_backend_service_id
}

output "bucket_name" {
  description = "Bucket that holds the published rules."
  value       = module.gorules.bucket_name
}
