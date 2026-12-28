# GoRules on Google Cloud

Terraform module for deploying [GoRules](https://gorules.io) on Cloud Run.

> [!NOTE]
> **Alpha**
>
> This module is new. Variables and outputs may change between releases.

## Architecture

```mermaid
flowchart TB
    Internet((Internet))

    subgraph Run["Cloud Run"]
        BRMS[BRMS]
        Agent[Agent]
    end

    subgraph VPC["VPC network"]
        Endpoint[Private Service Connect endpoint]
    end

    SQL[(Cloud SQL<br/>PostgreSQL)]
    Bucket[(Cloud Storage bucket)]
    Secrets[(Secret Manager)]

    Internet -->|HTTPS| BRMS
    Internet -->|HTTPS| Agent
    BRMS --> Endpoint --> SQL
    BRMS --> Secrets
    BRMS --> Bucket
    Agent --> Bucket
```

- BRMS and the Agent are Cloud Run services. Each gets an HTTPS address under `run.app`, so BRMS works without a custom domain.
- The database has no public IP. BRMS reaches it over TLS through a Private Service Connect endpoint in a VPC network. The module creates the network unless you pass an existing one.
- The services run as their own service accounts. BRMS writes to the bucket and the Agent reads it, both without keys.
- The cookie secret, the master key and the database password are generated at apply time and stored in Secret Manager. They are not written to the Terraform state.
- An Agent without BRMS needs no network and no database.

## Deployment patterns

| Pattern | Components | Example |
| ------- | ---------- | ------- |
| Full stack | BRMS + Agent + Cloud SQL + bucket | [full-stack](examples/full-stack) |
| Agent only | Agent + bucket | [agent-only](examples/agent-only) |
| Existing network | Full stack in a VPC network you already have | [existing-network](examples/existing-network) |
| Multi-environment | One BRMS that publishes to Agents in other projects | [multi-environment](examples/multi-environment) |
| Shared load balancer | Agents of several stacks behind one load balancer | [shared-load-balancer](examples/shared-load-balancer) |

## Requirements

| Name | Version |
| ---- | ------- |
| Terraform | >= 1.14 |
| hashicorp/google | >= 8.0 |
| hashicorp/random | >= 3.8 |

The deployer needs Owner on the project.

## Quick start

Sign in and store the license key in Secret Manager:

```bash
gcloud auth application-default login
gcloud services enable secretmanager.googleapis.com --project my-project-id

printf '%s' "$GORULES_LICENSE_KEY" | gcloud secrets create gorules-license-key \
  --project my-project-id --data-file=-
```

```hcl
provider "google" {
  project = "my-project-id"
  region  = "europe-west1"
}

module "gorules" {
  source = "git::https://github.com/gorules/terraform-modules.git//gcp?ref=<commit>"

  project_id   = "my-project-id"
  region       = "europe-west1"
  project_name = "gorules"
  environment  = "prod"

  brms = {
    license_key_secret_id = "projects/my-project-id/secrets/gorules-license-key"
    max_instances         = 4
  }

  agent = {
    max_instances = 20
  }
}
```

The `brms_url` and `agent_url` outputs are the HTTPS addresses.

To remove everything, first apply with `database.deletion_protection = false` and `storage.force_destroy = true`, then run `terraform destroy`. With BRMS the destroy can stop at the subnet, because Cloud Run keeps addresses in it for 1 to 2 hours after the service is gone. Only the network and subnet are left at that point. Run `terraform destroy` again later.

## Variables

| Name | Default | Description |
| ---- | ------- | ----------- |
| `project_id` | required | Google Cloud project ID. |
| `region` | required | Region for all resources, e.g. `europe-west1`. |
| `project_name` | required | Used in resource names. Together with `environment` at most 23 characters. |
| `environment` | required | Used in resource names, e.g. `dev`, `prod`. |
| `labels` | `{}` | Merged with `project`, `environment` and `managed-by`. |
| `enable_apis` | `true` | Enables the Google Cloud APIs the module needs. They stay enabled after a destroy. |
| `notification_channels` | `[]` | Cloud Monitoring notification channels that get alert notifications. See [Alerts](#alerts). |
| `network.internal` | `false` | Makes BRMS and the Agent reachable only from inside the project's networks. See [Internal services](#internal-services). |
| `network.cidr` | `10.0.0.0/24` | Range of the subnet the module creates for BRMS to reach the database, `/26` or larger. |
| `network.network_id`, `network.subnetwork_id` | none | Existing network and subnet instead of new ones. See [Existing network](#existing-network). |
| `storage.versioning` | `true` | Keeps previous versions of overwritten objects. |
| `storage.bucket_name` | none | Existing bucket instead of a new one. See [Existing bucket](#existing-bucket). |
| `storage.force_destroy` | `false` | Lets a destroy delete the bucket together with the rules in it. |
| `database` | `{}` | PostgreSQL settings for BRMS, see below. |
| `brms` | `null` | BRMS settings, see below. Omit to skip BRMS. |
| `agent` | `null` | Agent settings, see below. Omit to skip the Agent. |
| `attached_agents` | `{}` | Agents of other stacks on this stack's load balancer. See [Shared load balancer](#shared-load-balancer). |

### BRMS and Agent

Both take the same settings, plus the BRMS-only ones marked below.

| Name | Default | Description |
| ---- | ------- | ----------- |
| `image` | `docker.io/gorules/brms:latest`, `docker.io/gorules/agent:latest` | Container image. See [Container images](#container-images). |
| `cpu` | `1` | vCPU per instance: `1`, `2`, `4`, `6` or `8`. |
| `memory` | `2Gi` (BRMS), `1Gi` (Agent) | Memory per instance, e.g. `512Mi` or `2Gi`. At most 4 GiB per vCPU. |
| `min_instances` | `1` | At least 1. Instances are always on. |
| `max_instances` | required | |
| `cpu_target` | `60` | Average CPU percentage that triggers scaling, `10` to `90`. |
| `domain` | none | Custom domain. See [Custom domains](#custom-domains). |
| `certificate_id` | none | Certificate Manager certificate for `domain`. Omit for a Google-managed certificate. |
| `allowed_cidr_blocks` | none | Client ranges allowed in. Needs `domain`. Omit to allow everyone. |
| `shared_load_balancer` | `false` | Agent only. Serves `domain` from the load balancer of another stack. See [Shared load balancer](#shared-load-balancer). |
| `env` | `[]` | Extra environment variables, `[{ name, value }]`. |
| `secrets` | `{}` | Extra secret environment variables. See [Secrets](#secrets). |
| `license_key_secret_id` | required | BRMS only. Secret Manager secret with the GoRules license key. |
| `secrets_provider` | `env` | BRMS only. See [Secrets encryption](#secrets-encryption). |
| `kms_key_id` | none | BRMS only. Existing Cloud KMS key for `gcp-kms`. |
| `ai` | none | BRMS only. See [AI assistant](#ai-assistant). |

### Database

| Name | Default | Description |
| ---- | ------- | ----------- |
| `version` | `17` | PostgreSQL major version: `16`, `17` or `18`. |
| `tier` | `db-custom-1-3840` | Machine type, `db-custom-<vCPU>-<memory MB>`. A `db-perf-optimized-*` tier selects the Enterprise Plus edition. |
| `disk_size_gb` | `10` | Size at creation. Grows automatically. Later changes are ignored. |
| `high_availability` | `false` | Standby instance in a second zone. |
| `retained_backups` | `7` | Daily backups to keep. Point-in-time recovery is on. |
| `deletion_protection` | `true` | Blocks deletion of the instance. |
| `password_version` | `1` | Raise it to rotate the database password. |
| `auth` | `secrets` | How BRMS logs in to the database: `secrets` or `iam`. |

Raising `password_version` generates a new password, stores it as a new secret version and restarts BRMS with it.

With `auth = "iam"` BRMS logs in as its service account with short-lived tokens. No database password is created. This needs BRMS 2.2.24 or later.

> [!CAUTION]
> **Choose `auth` when the stack is created.** After a switch BRMS does not start, because the tables belong to the previous database user. A switch to `iam` also deletes the database password secret.

## Internal services

```hcl
network = {
  internal = true
}
```

BRMS and the Agent keep their `run.app` addresses but only accept requests from VPC networks in the same project and from networks connected to them by VPN or Interconnect. Callers without a public IP need Private Google Access on their subnet.

Outbound traffic still reaches the internet, which BRMS needs for its license check. `domain` can't be used with internal services.

## Custom domains

```hcl
brms = {
  # ...
  domain = "brms.example.com"
}
```

BRMS and the Agent can each have a custom domain. Setting one creates a global load balancer shared by both services. A service with a domain is only reachable through the load balancer and its `run.app` address is turned off.

After the apply, add an A record for the domain that points at the `load_balancer_ip` output. Without `certificate_id`, Certificate Manager issues a certificate once the record resolves and renews it. The record must point only at the load balancer. HTTP requests are redirected to HTTPS.

To use your own certificate, upload it to Certificate Manager in the `global` location and set `certificate_id` to `projects/<project>/locations/global/certificates/<name>`.

`allowed_cidr_blocks` limits a domain to the listed client ranges with a Cloud Armor policy. Other clients get a 403. Google's documentation requires the load balancer to be reachable from the internet to issue and renew a managed certificate, so use `certificate_id` with a restricted list.

## Shared load balancer

Agents of several stacks can share one load balancer, for example one stack per tenant. The stack that owns it can be any stack with a `domain`. All stacks must be in the same project.

The other stacks set `shared_load_balancer`:

```hcl
agent = {
  # ...
  domain               = "tenant-a.agent.example.com"
  shared_load_balancer = true
}
```

Such an Agent gets a backend service but no load balancer of its own. As with any domain, its `run.app` address is turned off. `allowed_cidr_blocks` still applies to it. The `agent_backend_service_id` output is its backend service.

The owner routes the domain to it:

```hcl
attached_agents = {
  tenant-a = {
    domain             = "tenant-a.agent.example.com"
    backend_service_id = "projects/my-project-id/global/backendServices/tenant-a-prod-agent"
  }
}
```

The owner gets a certificate for each attached domain, the same way as for its own. `certificate_id` works there too. Set it for an Agent with `allowed_cidr_blocks`, as described in [Custom domains](#custom-domains).

A new route takes a few minutes to reach the load balancer. Until then the owner's own service answers for the domain, so point the domain at the owner's `load_balancer_ip` after that.

Apply the Agent stack before it is added to `attached_agents`. To remove it, take it out of `attached_agents` and apply the owner first. Google doesn't delete a backend service that a load balancer still uses.

## Existing network

```hcl
network = {
  network_id    = "projects/my-project-id/global/networks/corp"
  subnetwork_id = "projects/my-project-id/regions/europe-west1/subnetworks/apps"
}
```

BRMS can use a network you already have. The network and the subnet must be in the same project as the stack. The subnet must be in `region` and `/26` or larger. `network.cidr` is not used.

Terraform must know both IDs at plan time. For a network created in the same configuration, build them from its `name`. Its `id` is not known until apply.

Cloud SQL puts the database endpoint in the network through a service connection policy. A network takes one policy per region for Cloud SQL, so the module does not add one to an existing network. Create it if the network has none:

```bash
gcloud network-connectivity service-connection-policies create cloud-sql \
  --project my-project-id --region europe-west1 \
  --network corp --service-class google-cloud-sql --subnets apps
```

The endpoint gets an address from the subnets of the policy. If firewall rules limit egress in the network, allow the BRMS subnet to reach it on port 5432.

## Existing bucket

```hcl
storage = {
  bucket_name = "corp-rules"
}
```

BRMS and the Agent can use a bucket you already have. The module gives the Agent Storage Object Viewer on it. BRMS gets Storage Object User and Storage Legacy Bucket Reader.

## Secrets

```hcl
brms = {
  # ...
  secrets = {
    SSO_OAUTH2_CLIENT_SECRET = "projects/my-project-id/secrets/sso-client-secret"
  }
}
```

Secret values stay in Secret Manager. Pass the secret ID and the module gives the service account access to it. Instances read the latest version when they start. To pin a version, add `/versions/<number>` to the ID.

## Secrets encryption

BRMS encrypts secrets stored in rules with a key that the module creates:

- `env` (default): a random master key, generated once and stored in Secret Manager.
- `gcp-kms`: a Cloud KMS key. The key never leaves Cloud KMS.

To use your own key, set `brms.kms_key_id` to `projects/<project>/locations/<location>/keyRings/<ring>/cryptoKeys/<key>`. The module gives BRMS Cloud KMS CryptoKey Encrypter/Decrypter on it.

> [!CAUTION]
> **Never delete the key.** Deleting the master key secret or destroying the Cloud KMS key versions makes all BRMS secrets unreadable.
>
> **Choose `secrets_provider` and `kms_key_id` before first use.** Switching them later makes existing BRMS secrets unreadable.

## AI assistant

```hcl
brms = {
  # ...
  ai = {
    provider          = "anthropic"
    model             = "claude-sonnet-4-6"
    api_key_secret_id = "projects/my-project-id/secrets/anthropic-api-key"
  }
}
```

| Name | Default | Description |
| ---- | ------- | ----------- |
| `provider` | required | `openai`, `anthropic`, `google`, `google-vertex` or `azure-openai`. |
| `model` | required | Model name. For `azure-openai`, the deployment name. |
| `api_key_secret_id` | required | Secret Manager secret with the API key. Not used with `google-vertex`. |
| `temperature` | `0.4` | 0 to 2. |
| `max_output_tokens` | `32000` | |
| `thinking_level` | `medium` | `high` or `medium`. |
| `context_window` | none | Overrides the context window size. |
| `azure_resource_name` | none | Required for `azure-openai`. |
| `vertex_location` | `region` | Vertex AI location for `google-vertex`. |

With `google-vertex` BRMS calls Vertex AI as its service account. The module gives it Vertex AI User on the project.

## Alerts

BRMS and the Agent get four alert policies each, named after the service, e.g. `gorules-prod-brms-cpu-high`. Set `notification_channels` to get notified. Without it the alerts still show in Cloud Monitoring.

| Alert | Fires when |
| ----- | ---------- |
| `cpu-high` | Average CPU is above 80% for 5 minutes. |
| `memory-high` | Average memory is above 80% for 5 minutes. |
| `5xx` | More than 50 requests fail with a 5xx status in 5 minutes. |
| `unhealthy` | An instance fails 3 or more liveness or readiness checks in 5 minutes. |

## Publishing rules

BRMS publishes releases to the bucket and the Agent loads them from there. In BRMS, add an environment deployment of type Google Cloud Storage. Turn IAM on and set the bucket to the `bucket_name` output.

BRMS can also publish to buckets of Agents in other projects. See the [multi-environment](examples/multi-environment) example.

To password-protect releases, set the same `RELEASE_ZIP_PASSWORD` in `brms.secrets` and `agent.secrets`. BRMS encrypts the release zips with it and the Agent decrypts them.

## Container images

Cloud Run pulls Docker Hub images through Google's mirror, `mirror.gcr.io`. A first deployment can fail with `Image 'mirror.gcr.io/gorules/brms:latest' not found` when the mirror doesn't have the tag yet. Run `terraform apply` again.

For production, pull the images through an Artifact Registry remote repository and set the `image` fields:

```bash
gcloud artifacts repositories create gorules --project my-project-id \
  --location europe-west1 --repository-format docker \
  --mode remote-repository --remote-docker-repo DOCKER-HUB
```

```hcl
image = "europe-west1-docker.pkg.dev/my-project-id/gorules/gorules/brms:latest"
```

## Outputs

| Name | Description |
| ---- | ----------- |
| `brms_url`, `agent_url` | HTTPS addresses. |
| `brms_service_account_email`, `agent_service_account_email` | Service accounts the services run as. |
| `bucket_name` | Bucket that holds the published rules. |
| `database_instance_name`, `database_host` | Cloud SQL instance and its private DNS name. |
| `kms_key_id` | Cloud KMS key, with `gcp-kms`. |
| `network_id`, `subnetwork_id` | Network and subnet BRMS uses. |
| `load_balancer_ip` | Address to point custom domains at. |
| `agent_backend_service_id` | Backend service of an Agent with a domain, for `attached_agents`. |
