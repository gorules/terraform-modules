mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "123456789012"
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email  = "sa@example-project.iam.gserviceaccount.com"
      member = "serviceAccount:sa@example-project.iam.gserviceaccount.com"
    }
  }

  mock_resource "google_secret_manager_secret" {
    defaults = {
      id = "projects/example-project/secrets/generated"
    }
  }

  mock_resource "google_sql_database_instance" {
    defaults = {
      dns_names = [
        { name = "abc.def.europe-west1.sql.goog.", connection_type = "PRIVATE_SERVICE_CONNECT", dns_scope = "INSTANCE" },
        { name = "abc.def.europe-west1.sql-psc.goog.", connection_type = "PRIVATE_SERVICE_CONNECT", dns_scope = "INSTANCE" },
      ]
      server_ca_cert = [
        { cert = "pem", common_name = "", create_time = "", expiration_time = "", sha1_fingerprint = "" },
      ]
    }
  }
}

variables {
  project_id   = "example-project"
  region       = "europe-west1"
  project_name = "gorules"
  environment  = "prod"
  agent        = { max_instances = 4 }
}

run "agent_only" {
  command = plan

  assert {
    condition     = output.agent_url == "https://gorules-prod-agent-123456789012.europe-west1.run.app"
    error_message = "agent_url is not the deterministic run.app address."
  }

  assert {
    condition     = google_storage_bucket_iam_member.agent[0].role == "roles/storage.objectViewer"
    error_message = "The Agent must only read the bucket."
  }

  assert {
    condition     = length(google_storage_bucket.main) == 1
    error_message = "A bucket is created when storage.bucket_name is not set."
  }
}

run "existing_bucket" {
  command = plan

  variables {
    storage = { bucket_name = "corp-rules" }
  }

  assert {
    condition     = length(google_storage_bucket.main) == 0 && output.bucket_name == "corp-rules"
    error_message = "An existing bucket must be used as is."
  }
}

run "full_stack" {
  command = apply

  variables {
    brms = {
      license_key_secret_id = "projects/example-project/secrets/gorules-license-key"
      max_instances         = 4
    }
  }

  assert {
    condition     = output.brms_url == "https://gorules-prod-brms-123456789012.europe-west1.run.app"
    error_message = "brms_url is not the deterministic run.app address."
  }

  assert {
    condition     = output.database_host == "abc.def.europe-west1.sql-psc.goog"
    error_message = "database_host must be the automatic endpoint name without the trailing dot."
  }

  assert {
    condition     = toset(keys(google_storage_bucket_iam_member.brms)) == toset(["roles/storage.objectUser", "roles/storage.legacyBucketReader"])
    error_message = "BRMS needs object access plus bucket metadata."
  }

  assert {
    condition     = toset(keys(google_secret_manager_secret.generated)) == toset(["cookie-secret", "secrets-master-key"])
    error_message = "The env secrets provider needs a cookie secret and a master key."
  }

  assert {
    condition     = length(google_kms_crypto_key.brms) == 0
    error_message = "No KMS key without gcp-kms."
  }

  assert {
    condition     = google_sql_user.brms[0].name == "gorules" && length(google_secret_manager_secret.database_password) == 1
    error_message = "The default database login is a password user."
  }
}

run "iam_database" {
  command = apply

  variables {
    brms = {
      license_key_secret_id = "projects/example-project/secrets/gorules-license-key"
      max_instances         = 4
    }
    database = { auth = "iam" }
  }

  assert {
    condition     = google_sql_user.brms[0].name == "sa@example-project.iam" && google_sql_user.brms[0].type == "CLOUD_IAM_SERVICE_ACCOUNT"
    error_message = "The IAM database user is the service account without .gserviceaccount.com."
  }

  assert {
    condition     = google_project_iam_member.brms_database[0].role == "roles/cloudsql.instanceUser"
    error_message = "The service account needs the role that allows IAM logins."
  }

  assert {
    condition     = length(google_secret_manager_secret.database_password) == 0
    error_message = "No database password with IAM."
  }
}

run "iam_database_user_too_long" {
  command = plan

  variables {
    project_id   = "example-project-with-long-name"
    project_name = "gorules-rule-engine"
    database     = { auth = "iam" }
  }

  expect_failures = [var.database]
}

run "kms_and_vertex" {
  command = plan

  variables {
    brms = {
      license_key_secret_id = "projects/example-project/secrets/gorules-license-key"
      max_instances         = 4
      secrets_provider      = "gcp-kms"
      ai                    = { provider = "google-vertex", model = "gemini-2.5-pro" }
    }
  }

  assert {
    condition     = length(google_kms_crypto_key.brms) == 1 && toset(keys(google_secret_manager_secret.generated)) == toset(["cookie-secret"])
    error_message = "gcp-kms creates a key and no master key."
  }

  assert {
    condition     = google_project_iam_member.brms_vertex[0].role == "roles/aiplatform.user"
    error_message = "google-vertex needs the Vertex AI user role."
  }
}

run "ai_key_required" {
  command = plan

  variables {
    brms = {
      license_key_secret_id = "projects/example-project/secrets/gorules-license-key"
      max_instances         = 4
      ai                    = { provider = "anthropic", model = "claude-sonnet-4-6" }
    }
  }

  expect_failures = [var.brms]
}

run "custom_domain" {
  command = apply

  variables {
    agent = {
      max_instances       = 4
      domain              = "agent.example.com"
      allowed_cidr_blocks = [for i in range(12) : "10.${i}.0.0/16"]
    }
    brms = {
      license_key_secret_id = "projects/example-project/secrets/gorules-license-key"
      max_instances         = 4
    }
  }

  assert {
    condition     = output.agent_url == "https://agent.example.com"
    error_message = "agent_url must be the custom domain."
  }

  assert {
    condition     = output.brms_url == "https://gorules-prod-brms-123456789012.europe-west1.run.app"
    error_message = "A service without a domain stays on run.app."
  }

  assert {
    condition     = keys(google_compute_backend_service.main) == ["agent"]
    error_message = "Only services with a domain get a backend."
  }

  # 12 ranges make two allow rules, plus the deny rule.
  assert {
    condition     = length(google_compute_security_policy.main["agent"].rule) == 3
    error_message = "allowed_cidr_blocks must be split into rules of 10 with a final deny."
  }

  assert {
    condition     = length(google_certificate_manager_certificate.main) == 1
    error_message = "A domain without certificate_id gets a managed certificate."
  }
}

run "cidr_blocks_need_domain" {
  command = plan

  variables {
    agent = {
      max_instances       = 4
      allowed_cidr_blocks = ["10.0.0.0/8"]
    }
  }

  expect_failures = [var.agent]
}

run "internal_excludes_domain" {
  command = plan

  variables {
    network = { internal = true }
    agent = {
      max_instances = 4
      domain        = "agent.example.com"
    }
  }

  expect_failures = [var.network]
}

run "name_too_long" {
  command = plan

  variables {
    project_name = "a-very-long-project-name"
  }

  expect_failures = [var.project_name]
}

run "memory_out_of_range" {
  command = plan

  module {
    source = "./modules/service"
  }

  variables {
    name                  = "gorules-prod-agent"
    labels                = {}
    service_account_email = "agent@example-project.iam.gserviceaccount.com"
    image                 = "docker.io/gorules/agent:latest"
    port                  = 8080
    cpu                   = 1
    memory                = "8Gi"
    min_instances         = 1
    max_instances         = 4
    cpu_target            = 60
    ingress               = "INGRESS_TRAFFIC_ALL"
    env                   = []
    secrets               = {}
    notification_channels = []
  }

  expect_failures = [var.memory]
}
