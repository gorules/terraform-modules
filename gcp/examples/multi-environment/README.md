# Multi-environment

One BRMS publishes rules to Agents in other Google Cloud projects.

```mermaid
flowchart TB
    subgraph Management["Management project"]
        BRMS[BRMS]
        SQL[(Cloud SQL)]
        DevBucket[(Dev bucket)]
        DevAgent[Dev Agent]

        BRMS --> SQL
        BRMS --> DevBucket --> DevAgent
    end

    subgraph Staging["Staging project"]
        StagingBucket[(Staging bucket)] --> StagingAgent[Staging Agent]
    end

    subgraph Prod["Prod project"]
        ProdBucket[(Prod bucket)] --> ProdAgent[Prod Agent]
    end

    BRMS -->|publish| StagingBucket
    BRMS -->|publish| ProdBucket
```

| Folder | Components |
| ------ | ---------- |
| [management-project](management-project) | BRMS + Cloud SQL + dev Agent + dev bucket |
| [staging-project](staging-project) | Agent + bucket |
| [prod-project](prod-project) | Agent + bucket |

## Deploy

Start with the management project. The other projects give its BRMS service account access to their buckets, so the account has to exist first.

```bash
cd management-project
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
```

Copy the `brms_service_account_email` output into `terraform.tfvars` of the staging and prod projects, then apply each of them the same way.

In BRMS, add one environment deployment of type Google Cloud Storage per project. Turn IAM on and set the bucket to that project's `bucket_name` output.

To add an environment, copy `staging-project` and change `environment` in its `main.tf`.
