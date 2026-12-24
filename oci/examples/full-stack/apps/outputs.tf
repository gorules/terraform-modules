output "brms_url" {
  description = "Address of BRMS."
  value       = module.gorules.brms_url
}

output "agent_url" {
  description = "Address of the Agent."
  value       = module.gorules.agent_url
}

output "load_balancer_ips" {
  description = "Addresses to point the DNS records at."
  value       = module.gorules.load_balancer_ips
}
