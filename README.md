# GoRules Terraform Modules

Terraform modules for deploying [GoRules](https://gorules.io) on cloud infrastructure.

## Available Modules

| Cloud | Path | Description |
|-------|------|-------------|
| AWS | [aws/](aws/) | ECS Fargate deployment with Aurora Serverless v2, S3, ALB |
| Google Cloud | [gcp/](gcp/) | Cloud Run deployment with Cloud SQL for PostgreSQL, Cloud Storage (alpha) |
| Oracle Cloud | [oci/](oci/) | OKE deployment with PostgreSQL, Object Storage, Vault (alpha) |

## What is GoRules?

GoRules is a Business Rules Management System (BRMS) for managing and executing business rules. It has two components:

- **BRMS** - Management UI and API for creating, editing, and publishing rules. Requires a database and S3 storage.
- **Agent** - Stateless rule execution engine that pulls published rules from S3. Scales independently from BRMS.

## Getting Started

See the documentation of the [AWS](aws/), [Google Cloud](gcp/) or [Oracle Cloud](oci/) module for usage instructions and examples.

## Documentation

Full documentation is in the [project Wiki](https://github.com/gorules/terraform-modules/wiki).
