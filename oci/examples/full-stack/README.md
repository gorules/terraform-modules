# Full stack

BRMS and the Agent on a new cluster. The example is applied in two steps, because the cluster has to exist before anything can be installed on it.

| Folder | Components |
| ------ | ---------- |
| [infrastructure](infrastructure) | Network + cluster + database + vault + bucket |
| [apps](apps) | BRMS + Agent + load balancers |

## Deploy

You need a storage user, a certificate and a license key. The [quick start](../../README.md#quick-start) explains how to prepare them.

Apply the infrastructure first:

```bash
cd infrastructure
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
```

Then the apps:

```bash
cd ../apps
cp terraform.tfvars.example terraform.tfvars
export TF_VAR_secrets="$(cat ~/gorules-secrets.json)"
terraform init
terraform apply
```

`apps` reads the outputs of `infrastructure` from its local state file. If you keep the state in a remote backend, change `terraform_remote_state` in `apps/main.tf`.

A new image or more replicas only need an apply in `apps`.

## Remove

Destroy `apps` first, then empty the bucket and destroy `infrastructure`. See [Removing the stack](../../README.md#removing-the-stack).
