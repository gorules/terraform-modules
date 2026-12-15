output "agent_url" {
  description = "HTTPS address of the Agent."
  value       = module.gorules.agent_url
}

output "load_balancer_ip" {
  description = "Address to point every domain at, the attached ones too."
  value       = module.gorules.load_balancer_ip
}
