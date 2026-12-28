# GoRules on Oracle Cloud

Terraform module for deploying [GoRules](https://gorules.io) on Oracle Kubernetes Engine (OKE).

> [!NOTE]
> **Alpha**
>
> This module is new. Variables and outputs may change between releases.

## Architecture

```mermaid
flowchart TB
    Clients((Clients))

    subgraph VCN["VCN"]
        subgraph LB["Load balancer subnet"]
            BRMS_LB[BRMS load balancer]
            Agent_LB[Agent load balancer]
        end

        subgraph Private["Private subnet"]
            BRMS[BRMS pods]
            Agent[Agent pods]
            DB[(PostgreSQL)]
        end
    end

    Vault[(Vault)]
    Bucket[(Object Storage bucket)]

    Clients -->|HTTPS| BRMS_LB --> BRMS
    Clients --> Agent_LB --> Agent
    BRMS --> DB
    BRMS --> Vault
    BRMS --> Bucket
    Agent --> Bucket
```

- BRMS and the Agent run on an OKE cluster with a managed node pool. Each has its own load balancer.
- Nodes, pods and the database have no public addresses. All traffic rules are in network security groups.
- Vault generates the database password. BRMS reads it with its workload identity. The password is not stored in the cluster or the Terraform state.
- The nodes block pods from the instance metadata service, which hands out the credentials of the node.

## Two steps

The module is applied in two steps, because the cluster has to exist before anything can be installed on it.

| Step | Module | Creates |
| ---- | ------ | ------- |
| Infrastructure | `oci` | Network, cluster, database, vault, bucket, access policies |
| Apps | `oci/modules/apps` | BRMS, Agent, load balancers |

Day to day changes such as a new image, more replicas or another client range only need the second step. The [full-stack](examples/full-stack) example has both.

## Deployment patterns

| Pattern | Components | See |
| ------- | ---------- | --- |
| Full stack | BRMS + Agent + PostgreSQL + bucket | [full-stack](examples/full-stack) |
| Agent only | Agent + bucket | [Agent only](#agent-only) |
| Internal | Full stack on private addresses | [Internal deployment](#internal-deployment) |
| Existing network | Full stack in a VCN you already have | [Existing network](#existing-network) |

## Requirements

| Name | Version |
| ---- | ------- |
| Terraform | >= 1.14 |
| oracle/oci | >= 10.1 |
| hashicorp/kubernetes | >= 3.2.1 |
| hashicorp/helm | >= 3.1.1 |
| hashicorp/random | >= 3.8 |
| BRMS | >= 2.3.2 |

You also need:

- The OCI CLI with a profile in `~/.oci/config`. The apps step uses it to sign in to the cluster.
- Rights to manage the network, cluster, database, vault, bucket, alarms and policies in the compartment. With `logs`, also logging. The person who runs the apps step needs `manage cluster-family`.
- A domain for BRMS with a certificate. BRMS does not work over plain HTTP.
- A GoRules license key.
- A paid or trial tenancy. Always Free has no enhanced clusters and no PostgreSQL.

## Quick start

### 1. Storage user

BRMS and the Agent use the S3 compatible API of Object Storage, which only accepts the access key of a user. In the OCI console:

1. Create a user for GoRules in the identity domain. It has to be a regular user with an email address.
2. Create a group and add the user to it. Copy the OCID of the group.
3. Open the user and create a Customer Secret Key. Copy both parts.

The module gives the group access to the rules bucket only.

### 2. Infrastructure

```bash
cd examples/full-stack/infrastructure
cp terraform.tfvars.example terraform.tfvars
```

Fill in `terraform.tfvars`:

- `api_allowed_cidr_blocks` must include the address you run Terraform from.
- Set `home_region` when the stack is not in the home region of the tenancy. OCI accepts access policies there only.
- Set `oci_profile` when your profile is not `DEFAULT`.

```bash
terraform init
terraform apply
```

### 3. Apps

```bash
cd ../apps
cp terraform.tfvars.example terraform.tfvars
```

Fill in `terraform.tfvars` and put the certificate and its private key at the paths you set there. Write the secrets to a JSON file outside the repository:

```json
{
  "license_key": "...",
  "storage_access_key_id": "...",
  "storage_secret_access_key": "..."
}
```

```bash
export TF_VAR_secrets="$(cat ~/gorules-secrets.json)"
terraform init
terraform apply
```

Point the DNS record of the BRMS domain at the address in the `load_balancer_ips` output. The module can also do this with [`dns_zone_id`](#dns).

> [!IMPORTANT]
> The first user who signs in to BRMS becomes its administrator. Do this before you open `allowed_cidr_blocks` to more people.

### 4. Publishing rules

In BRMS, create a deployment of type AWS S3 and attach it to an environment:

| Field | Value |
| ----- | ----- |
| Bucket | `bucket_name` output |
| Region | Your region, e.g. `eu-frankfurt-1` |
| Endpoint | `storage_endpoint` output |
| Force path style | On |
| Authenticate using IAM | On. BRMS then uses the storage key from the apps step. |

The Agent picks up new releases from the bucket within seconds.

### Using the modules in your own code

Copy the two folders of the example and change the `source` lines. The infrastructure step takes a second `oci` provider for the home region:

```hcl
module "gorules" {
  source = "git::https://github.com/gorules/terraform-modules.git//oci?ref=<commit>"

  providers = {
    oci      = oci
    oci.home = oci.home
  }

  # ...
}
```

The example signs in with an API key. For a session made with `oci session authenticate`, add `auth = "SecurityToken"` to the `oci` providers and `"--auth", "security_token"` to the arguments in `apps/main.tf`.

## Infrastructure variables

| Name | Default | Description |
| ---- | ------- | ----------- |
| `project_name`, `environment` | required | Used in resource names. Do not change them later. |
| `region` | required | Region identifier. |
| `compartment_id` | required | Compartment for all resources. |
| `tags` | `{}` | Freeform tags, merged with `Project`, `Environment` and `ManagedBy`. |
| `alarm_topic_id` | none | Notifications topic for the alarms. See [Alarms](#alarms). |
| `logs` | none | Sends the container logs to OCI Logging. See [Logs](#logs). |
| `brms_secrets_provider` | `oci-vault` | `oci-vault` or `env`. See [Secrets encryption](#secrets-encryption). |

### `cluster`

| Name | Default | Description |
| ---- | ------- | ----------- |
| `api_allowed_cidr_blocks` | required | Client ranges allowed to reach the Kubernetes API. |
| `api_internal` | `false` | Leaves out the public address of the Kubernetes API. Set it when you create the stack. **A change replaces the cluster.** |
| `kubernetes_version` | newest at creation | With the patch version, e.g. `v1.37.1`. See [Upgrades](#upgrades). |
| `node_count` | `2` | Number of nodes. Existing nodes stay when you raise it. |
| `node_shape` | `VM.Standard.E5.Flex` | Must be an x86 flexible shape. |
| `node_ocpus`, `node_memory` | `2`, `16` | Per node, memory in GB. |
| `node_image_id` | newest at creation | See [Upgrades](#upgrades). |
| `services_cidr` | `10.96.0.0/16` | Must not overlap the VCN. **A change replaces the cluster.** |

### `database`

Set `database = null` for an Agent without BRMS.

| Name | Default | Description |
| ---- | ------- | ----------- |
| `version` | `17` | Major version, `14` to `18`. A higher version upgrades the database in place. See [Upgrades](#upgrades). |
| `shape` | `VM.Standard.E5.Flex` | |
| `ocpus`, `memory` | `1`, `16` | Per node, memory in GB. |
| `instance_count` | `1` | 2 or more for high availability. Set it when you create the stack. The module cannot raise it later. |
| `username` | `gorules_admin` | Set it when you create the stack. **A change deletes the database.** |
| `backup_retention_period` | `7` | Days, 1 to 35. Applies to daily backups and point in time recovery. |

> [!CAUTION]
> OCI PostgreSQL has no deletion protection. `terraform destroy` and `database = null` delete the database. Check every plan for a line that says the database must be replaced.

### `vcn`

| Name | Default | Description |
| ---- | ------- | ----------- |
| `create` | `true` | |
| `cidr` | `10.0.0.0/16` | Between `/16` and `/20`. |
| `internal` | `false` | Creates no public subnet. See [Internal deployment](#internal-deployment). |
| `nat_gateway` | `true` | Outbound internet access. See [Outbound traffic](#outbound-traffic). |
| `routes` | `{}` | Extra routes, `{ "192.168.0.0/16" = "ocid1.drg..." }`. Both subnets get them. |
| `id`, `private_subnet_id`, `lb_subnet_id` | none | Existing network, with `create = false`. |

### `storage`

| Name | Default | Description |
| ---- | ------- | ----------- |
| `access_group_id` | none | Group that gets read and write access to the bucket. Without it you create the policy yourself. |
| `agent_access_group_id` | none | Group that gets read access only. See [A separate key for the Agent](#a-separate-key-for-the-agent). |
| `versioning` | `true` | Keeps previous versions of overwritten objects. Set it when you create the stack. OCI cannot turn it off. |
| `create_bucket` | `true` | |
| `existing_bucket_name`, `existing_bucket_compartment_id` | none | Existing bucket, with `create_bucket = false`. |

### `vault`

| Name | Default | Description |
| ---- | ------- | ----------- |
| `protection_mode` | `SOFTWARE` | `SOFTWARE` or `HSM`. Choose before first use. |
| `vault_id`, `key_id` | none | Existing vault and AES key. The vault must be in `compartment_id`. Choose before first use. |

## Apps variables

| Name | Default | Description |
| ---- | ------- | ----------- |
| `platform` | required | The `platform` output of the infrastructure step. |
| `brms`, `agent` | `null` | Omit to skip. |
| `secrets` | required | See [Secrets](#secrets). |
| `secrets_revision` | `1` | Raise it after adding or changing a value in `secrets`. |

### `brms` and `agent`

| Name | Default | Description |
| ---- | ------- | ----------- |
| `image` | `docker.io/gorules/brms:nonroot`, `docker.io/gorules/agent:latest` | Full image name with a tag or digest. Pin a version, for BRMS one that ends in `-nonroot`. The registry must allow pulls without a login. |
| `cpu` | `500m` | CPU request per pod. |
| `memory` | `1Gi` (BRMS), `512Mi` (Agent) | Memory per pod. |
| `min_count` | `1` | Use 2 or more to stay up while a node is replaced. |
| `max_count` | required | |
| `cpu_target` | `60` | Average CPU percentage that triggers scaling. |
| `domain` | required (BRMS) | For the Agent it needs a certificate or `lb_internal = true`. |
| `dns_zone_id` | none | Zone in OCI DNS that gets the record for `domain`. See [DNS](#dns). |
| `certificate_id` | none | Certificate in OCI Certificates. See [HTTPS](#https). |
| `certificate` | none | PEM text of the certificate and its intermediates, instead of `certificate_id`. |
| `allowed_cidr_blocks` | required | Client ranges allowed in. |
| `lb_internal` | `false` | Gives the load balancer a private address only. A change makes a new load balancer with a new address. |
| `lb_http_only` | `false` | BRMS only. See [HTTPS](#https). |
| `lb_idle_timeout` | `60` | Seconds, up to 7200. |
| `lb_max_mbps` | `100` | Maximum bandwidth of the load balancer, 10 to 8000. |
| `chart_version` | pinned | Version of the Helm chart. |
| `env` | `[]` | Agent only. Extra environment variables, `[{ name, value }]`. |
| `helm_values` | none | BRMS only. See [More BRMS settings](#more-brms-settings). |
| `ai` | none | BRMS only. See [AI assistant](#ai-assistant). |

The pods scale between `min_count` and `max_count`, the nodes do not. Pods of the same app prefer different nodes. Raise `cluster.node_count` when pods stay pending.

## HTTPS

BRMS needs a certificate. For the Agent it is optional. Without one it serves plain HTTP on port 80. OCI does not issue public certificates, so you bring your own. There are two ways to pass it.

### OCI Certificates

Import the certificate, its intermediates and the private key into [OCI Certificates](https://docs.oracle.com/en-us/iaas/Content/certificates/home.htm), in the region and compartment of the stack. Then pass its OCID:

```hcl
brms = {
  # ...
  domain         = "brms.example.com"
  certificate_id = "ocid1.certificate.oc1..example"
}
```

Terraform and the cluster never see the private key. To renew, add a new version to the certificate in OCI. It needs the same subject as the old one. The load balancer picks it up in about a minute, without Terraform.

### Files

```hcl
brms = {
  # ...
  domain      = "brms.example.com"
  certificate = file("brms.crt")
}
```

Pass the private key as `secrets.brms_private_key` or `secrets.agent_private_key`. To renew, replace both files and apply the apps step.

You can change `certificate_id` or `certificate` and switch between them. The load balancer keeps its address.

### Ports and errors

If a new certificate does not show up, the reason is in the events of the load balancer: `kubectl describe service -n gorules gorules-brms-lb`. See [Cluster access](#cluster-access). Until it is solved, the old certificate stays in place.

Only port 443 is open. A request to `http://` gets no redirect. Between the load balancer and the pods the traffic is plain HTTP inside your VCN.

If something in front of the load balancer terminates TLS, set `lb_internal = true` and `lb_http_only = true` and leave out the certificate.

## DNS

With `dns_zone_id` the module creates the A record of `domain` in a zone of OCI DNS and keeps it on the address of the load balancer:

```hcl
brms = {
  # ...
  domain      = "brms.example.com"
  dns_zone_id = "ocid1.dns-zone.oc1..example"
}
```

The zone can be public or private. The person who runs the apps step needs `use dns` in its compartment. If the zone already has an A record for the domain, delete it first.

Without `dns_zone_id`, point the record at the address in the `load_balancer_ips` output yourself.

## Secrets

`secrets` is an ephemeral variable. Its values go to a Kubernetes Secret and never to the Terraform state, so Terraform needs them on every run.

| Name | Description |
| ---- | ----------- |
| `license_key` | Required for BRMS. |
| `storage_access_key_id`, `storage_secret_access_key` | Customer Secret Key of the storage user. |
| `brms_private_key`, `agent_private_key` | Private keys of the certificates. |
| `ai_api_key` | Required with `brms.ai`. |
| `master_key` | Required with `brms_secrets_provider = "env"`. |
| `brms`, `agent` | More secret values, see below. |

A new or changed value is only written when you raise `secrets_revision`. This also restarts the pods. If you forget it, the app runs without the new value and Terraform shows no error. A new certificate does not need it, a corrected private key for the same certificate does.

`secrets.brms` takes keys of the BRMS chart, for example `smtp-password` or `sso-oauth2-client-secret`. `secrets.agent` takes environment variables, for example `RELEASE_ZIP_PASSWORD`.

The cookie secret and the hash secret of BRMS are generated and kept in the state of the apps step. Treat that state as confidential. If the hash secret is lost, all access tokens stop working.

### A separate key for the Agent

By default the Agent uses the same storage key as BRMS, which can also change the rules. To give it a key that can only read:

1. Create a second group and user with its own Customer Secret Key.
2. Set `storage.agent_access_group_id` to the OCID of the group.
3. Pass the key in the apps step:

```json
{
  "agent": {
    "AWS_ACCESS_KEY_ID": "...",
    "AWS_SECRET_ACCESS_KEY": "..."
  }
}
```

## Secrets encryption

BRMS encrypts the secrets stored in rules with a key:

- `oci-vault` (default): a key in Vault. BRMS asks Vault to encrypt and decrypt. Its policy does not allow it to export the key.
- `env`: the `secrets.master_key` you supply, at least 32 characters. Keep a copy in a safe place.

> [!CAUTION]
> **Never delete the key.** All secrets stored in BRMS become unreadable. `terraform destroy` on the infrastructure step schedules the vault for deletion.
>
> **Choose `brms_secrets_provider` and the `vault` settings before first use.** Changing them later makes existing secrets unreadable.

## More BRMS settings

`helm_values` takes any value of the BRMS chart, for example mail and single sign-on:

```hcl
brms = {
  # ...
  helm_values = {
    brms = {
      smtp = {
        host     = "smtp.example.com"
        port     = 465
        username = "gorules"
        from     = "gorules@example.com"
      }
    }
  }
}
```

Put the password in `secrets.brms["smtp-password"]`. On a running stack, also raise `secrets_revision`. Secret values in `helm_values` are ignored and end up in the state.

Environment variables that the chart has no value for go in `helm_values.brms.extraEnv`, as a list of `{ name, value }`.

Without `smtp`, BRMS sends sign-in emails through GoRules.

## AI assistant

```hcl
brms = {
  # ...
  ai = {
    provider = "anthropic"
    model    = "claude-sonnet-4-6"
  }
}
```

Put the API key in `secrets.ai_api_key`. On a running stack, also raise `secrets_revision`.

| Name | Default | Description |
| ---- | ------- | ----------- |
| `provider` | required | `openai`, `anthropic`, `google` or `azure-openai`. |
| `model` | required | Model name. For `azure-openai`, the deployment name. |
| `temperature` | `0.4` | |
| `max_output_tokens` | `32000` | |
| `thinking_level` | `medium` | `high` or `medium`. |
| `context_window` | none | Overrides the context window size. |
| `azure_resource_name` | none | Required for `azure-openai`. |

## Agent only

```hcl
# infrastructure
database = null

# apps
agent = {
  max_count           = 10
  allowed_cidr_blocks = ["203.0.113.0/24"]
}
```

This creates no database and no vault. Leave out `brms` in the apps step. `secrets` then only needs the storage key.

In a copy of the example, also remove the BRMS variables and the `merge` around `secrets`.

## Internal deployment

```hcl
# infrastructure
vcn     = { internal = true }
cluster = { api_internal = true, api_allowed_cidr_blocks = ["10.0.0.0/8"] }

# apps
brms  = { lb_internal = true, /* ... */ }
agent = { lb_internal = true, /* ... */ }
```

Only the NAT gateway has a public address, for outbound traffic. The apps step has to run from a network that reaches the VCN, for example over VPN or FastConnect.

An OCI Bastion works too, in a subnet of its own. Give that subnet a security list with an egress rule to the Kubernetes API on port 6443. The subnets of the module have no such rule, so a bastion in them cannot connect.

For VPN or FastConnect, attach your dynamic routing gateway to the VCN after the first apply. The VCN is in the `vcn_id` output. Then add your networks to `vcn.routes` with the OCID of the gateway. Routes added by hand are removed by the next apply.

## Existing network

```hcl
vcn = {
  create            = false
  id                = "ocid1.vcn.oc1..example"
  private_subnet_id = "ocid1.subnet.oc1..example1"
  lb_subnet_id      = "ocid1.subnet.oc1..example2"
}
```

- `private_subnet_id` holds the nodes, pods, database and the private Kubernetes API endpoint. It must be a private regional subnet with a route to the Oracle services through a service gateway. BRMS also needs outbound internet access for the license check.
- `lb_subnet_id` holds the load balancers and the public Kubernetes API endpoint. It has to be a public subnet unless both are internal.
- With a private `lb_subnet_id`, also set `internal = true`.
- The VCN and both subnets need DNS labels. The private subnet must not have IPv6.
- For a VCN in another compartment, OKE needs [extra policies](https://docs.oracle.com/en-us/iaas/Content/ContEng/Concepts/contengpodnetworking_topic-OCI_CNI_plugin.htm).

The module puts its rules in network security groups. It does not change your security lists or route tables. OCI allows what either of them allows, so an open security list stays open.

## Outbound traffic

The stack needs outbound internet access:

- The nodes pull the BRMS and Agent images.
- BRMS checks its license and, without `smtp`, sends sign-in emails.

BRMS can call any address the private subnet has a route to, because its users can add HTTP requests to rules. This includes peered networks and your own data center. Limit it with route tables and only let people you trust use BRMS.

## Upgrades

The Kubernetes version and node image are picked when the stack is created and stay as they are. To upgrade, set `cluster.kubernetes_version` and apply. Move one minor version at a time. Once set, keep it set.

Terraform upgrades the cluster, then replaces the nodes one by one. Allow about 10 minutes for the cluster and 6 minutes for each node.

A change to the node shape, CPU, memory or image replaces the nodes the same way. `node_count` and `tags` do not. An app with `min_count = 1` is briefly down while its node is replaced. With 2 or more it stays up, but some requests can time out while a pod stops.

To get security updates for the nodes between upgrades, set `cluster.node_image_id` to a newer OKE image for the same Kubernetes version. The next Kubernetes upgrade needs a matching image or no `node_image_id`.

A higher `database.version` takes about 25 minutes. For about 15 of them the database is read only and BRMS cannot save changes. The Agent keeps working.

## Alarms

| Alarm | Fires when |
| ----- | ---------- |
| `nodes-cpu-high`, `nodes-memory-high` | Average of the nodes is above 80% for 3 minutes. |
| `database-cpu-high` | Average is above 80% over 5 minutes. |
| `brms-lb-5xx`, `agent-lb-5xx` | More than 10 responses per minute are 5xx for 2 minutes. |
| `brms-unhealthy-backends`, `agent-unhealthy-backends` | The load balancer can't reach a node for 2 minutes. |

Without `alarm_topic_id` the module creates a topic. Subscribe to it to get notified. Its OCID is in the `alarm_topic_id` output.

## Logs

Container logs stay on the nodes and are lost when a node is replaced. To keep them, send them to OCI Logging:

```hcl
logs = {
  dynamic_group_id = "ocid1.dynamicgroup.oc1..example"
  retention_days   = 30
}
```

The dynamic group has to contain the nodes. Create it with this matching rule and the OCID of the compartment:

```
instance.compartment.id = 'ocid1.compartment.oc1..example'
```

The nodes can write to this log group and not read from it. `retention_days` goes from 30 to 180 in steps of 30. In the console, look for the log group named after the project and environment.

New lines arrive every 3 minutes. The first logs of a new node can take half an hour. Lines written before that are included. The log group belongs to the stack. `terraform destroy` deletes it with all logs.

To read the logs on the nodes, use `kubectl`:

```bash
kubectl logs -n gorules deployment/brms-gorules-brms
```

## Cluster access

You only need `kubectl` to look into a problem. Get access with the OCI CLI:

```bash
oci ce cluster create-kubeconfig --cluster-id <cluster OCID> --kube-endpoint PUBLIC_ENDPOINT
kubectl get pods -n gorules
```

The cluster OCID is in the `cluster` output. With `api_internal = true` use `PRIVATE_ENDPOINT`.

## State

The example keeps the state in local files. To share it, create a private bucket with versioning and add a backend to both folders. Use a different `key` in each:

```hcl
terraform {
  backend "oci" {
    bucket    = "my-terraform-state"
    namespace = "my-namespace"
    region    = "eu-frankfurt-1"
    key       = "gorules/infrastructure.tfstate"
  }
}
```

Then point `terraform_remote_state` in `apps/main.tf` at the state of the infrastructure step:

```hcl
data "terraform_remote_state" "infrastructure" {
  backend = "oci"

  config = {
    bucket    = "my-terraform-state"
    namespace = "my-namespace"
    region    = "eu-frankfurt-1"
    key       = "gorules/infrastructure.tfstate"
  }
}
```

Add `config_file_profile` to both blocks when your profile is not `DEFAULT`.

The state of the apps step holds the cookie secret and the hash secret of BRMS. Limit who can read the bucket.

## Removing the stack

1. Run `terraform destroy` in the apps step. This also removes the load balancers.
2. Delete all objects in the bucket, including old versions. OCI does not delete a bucket that has objects in it.
3. Run `terraform destroy` in the infrastructure step.

Keep this order. The load balancers belong to the cluster and block the deletion of the network if they are left behind.

What stays behind:

- The vault and the database password, as pending deletion for up to 30 days.
- Automatic database backups, until they expire.
- The storage user and its key. Delete them yourself.

## Outputs

| Step | Name | Description |
| ---- | ---- | ----------- |
| Infrastructure | `platform` | Input for the apps step. |
| Infrastructure | `cluster` | Settings for the kubernetes and helm providers. |
| Infrastructure | `bucket_name`, `storage_endpoint` | For the deployment target in BRMS. |
| Infrastructure | `vcn_id` | VCN of the stack. |
| Infrastructure | `alarm_topic_id` | Topic that gets the alarms. |
| Apps | `brms_url`, `agent_url` | Addresses. |
| Apps | `load_balancer_ips` | Addresses to point the DNS records at. |
