# Shared load balancer

Agents of several stacks behind one load balancer, for example one stack per tenant.

```mermaid
flowchart TB
    Internet((Internet))

    subgraph Owner["Owner stack"]
        LB[Load balancer]
        Agent[Agent]
    end

    subgraph TenantA["Tenant stack"]
        TenantAgent[Agent]
    end

    Internet -->|agent.example.com| LB
    Internet -->|tenant-a.agent.example.com| LB
    LB --> Agent
    LB --> TenantAgent
```

| Folder | Components |
| ------ | ---------- |
| [owner](owner) | Load balancer + Agent + bucket |
| [tenant](tenant) | Agent + bucket |

All stacks are in the same project.

## Deploy

Apply the tenants first:

```bash
cd tenant
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
```

Then apply the owner the same way, with the `agent_backend_service_id` output of each tenant in `attached_agents`. Point every domain at the owner's `load_balancer_ip` output.

To add a tenant, copy `tenant`, change `project_name` and `domain`, apply it and add it to `attached_agents` of the owner.

To remove a tenant, take it out of `attached_agents` and apply the owner before you destroy the tenant.
