output "agent_url" {
  description = "HTTPS address of the Agent."
  value       = local.create_agent ? local.agent_url : null
}

output "agent_service_account_email" {
  description = "Service account the Agent runs as."
  value       = one(google_service_account.agent[*].email)
}

output "brms_url" {
  description = "HTTPS address of BRMS."
  value       = local.create_brms ? local.brms_url : null
}

output "brms_service_account_email" {
  description = "Service account BRMS runs as."
  value       = one(google_service_account.brms[*].email)
}

output "bucket_name" {
  description = "Bucket that holds the published rules."
  value       = local.create_agent || local.create_brms ? local.bucket_name : null
}

output "database_instance_name" {
  description = "Cloud SQL instance name."
  value       = one(google_sql_database_instance.main[*].name)
}

output "database_host" {
  description = "Private DNS name of the database."
  value       = local.database_host
}

output "kms_key_id" {
  description = "Cloud KMS key that encrypts secrets stored in BRMS."
  value       = local.kms_key_id
}

output "network_id" {
  description = "VPC network BRMS uses."
  value       = local.create_brms ? local.network_id : null
}

output "subnetwork_id" {
  description = "Subnet BRMS sends private traffic through."
  value       = local.create_brms ? local.subnetwork_id : null
}

output "load_balancer_ip" {
  description = "Address to point the custom domains at."
  value       = one(google_compute_global_address.lb[*].address)
}

output "agent_backend_service_id" {
  description = "Backend service of the Agent, for attached_agents of the stack it shares a load balancer with."
  value       = try(google_compute_backend_service.main["agent"].id, null)
}
