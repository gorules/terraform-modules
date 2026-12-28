output "brms_url" {
  description = "Address of BRMS."
  value       = local.brms_url
}

output "agent_url" {
  description = "Address of the Agent."
  value       = local.agent_url
}

output "load_balancer_ips" {
  description = "Addresses to point the DNS records of the domains at."
  value       = local.lb_ips
}
