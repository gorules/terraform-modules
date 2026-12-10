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
- The database has no public IP. BRMS reaches it over TLS through a Private Service Connect endpoint in a VPC network that the module creates.
- The services run as their own service accounts. BRMS writes to the bucket and the Agent reads it, both without keys.
- The cookie secret, the master key and the database password are generated at apply time and stored in Secret Manager. They are not written to the Terraform state.
- An Agent without BRMS needs no network and no database.

## Deployment patterns

| Pattern | Components | Example |
| ------- | ---------- | ------- |
| Full stack | BRMS + Agent + Cloud SQL + bucket | [full-stack](examples/full-stack) |
| Agent only | Agent + bucket | [agent-only](examples/agent-only) |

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
  source = "git::https://github.com/gorules/terraform-modules.git//gcp?ref=<tag>"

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

To remove everything, first apply with `database.deletion_protection = false`, then run `terraform destroy`. With BRMS the destroy can stop at the subnet, because Cloud Run keeps addresses in it for 1 to 2 hours after the service is gone. Only the network and subnet are left at that point. Run `terraform destroy` again later.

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
| `network.cidr` | `10.0.0.0/24` | Range of the subnet BRMS uses to reach the database, `/26` or larger. |
| `storage.versioning` | `true` | Keeps previous versions of overwritten objects. |
| `storage.bucket_name` | none | Existing bucket instead of a new one. See [Existing bucket](#existing-bucket). |
| `database` | `{}` | PostgreSQL settings for BRMS, see below. |
| `brms` | `null` | BRMS settings, see below. Omit to skip BRMS. |
| `agent` | `null` | Agent settings, see below. Omit to skip the Agent. |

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

Choose `auth` when the stack is created. On an existing database the tables belong to the previous user, so BRMS does not start after a switch.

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
| `network_id`, `subnetwork_id` | Network created for BRMS. |
| `load_balancer_ip` | Address to point custom domains at. |
