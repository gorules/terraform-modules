locals {
  name_prefix = "${var.project_name}-${var.environment}"

  labels = merge(
    {
      project     = var.project_name
      environment = var.environment
      managed-by  = "terraform"
    },
    var.labels
  )

  create_agent = var.agent != null
  create_brms  = var.brms != null

  ai         = try(var.brms.ai, null)
  use_kms    = local.create_brms && try(var.brms.secrets_provider, "env") == "gcp-kms"
  use_vertex = try(local.ai.provider, null) == "google-vertex"

  apis = var.enable_apis ? concat(
    ["iam.googleapis.com", "monitoring.googleapis.com", "run.googleapis.com", "storage.googleapis.com"],
    local.create_brms || length(try(var.agent.secrets, {})) > 0 ? ["secretmanager.googleapis.com"] : [],
    local.create_brms ? [
      "compute.googleapis.com",
      "dns.googleapis.com",
      "networkconnectivity.googleapis.com",
      "servicenetworking.googleapis.com",
      "sqladmin.googleapis.com",
    ] : [],
    length(local.domains) > 0 ? ["compute.googleapis.com"] : [],
    local.create_lb ? ["certificatemanager.googleapis.com"] : [],
    local.use_kms ? ["cloudkms.googleapis.com"] : [],
    local.use_vertex ? ["aiplatform.googleapis.com"] : []
  ) : []

  # Services with a domain only take traffic from the load balancer.
  domains = {
    for name, config in { agent = var.agent, brms = var.brms } : name => config.domain
    if try(config.domain, null) != null
  }

  # A shared Agent is served by the load balancer of another stack.
  lb_domains = {
    for name, domain in local.domains : name => domain
    if !(name == "agent" && try(var.agent.shared_load_balancer, false))
  }
  create_lb = length(local.lb_domains) > 0

  ingress = {
    for name in ["agent", "brms"] : name => (
      contains(keys(local.domains), name) ? "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER" :
      var.network.internal ? "INGRESS_TRAFFIC_INTERNAL_ONLY" : "INGRESS_TRAFFIC_ALL"
    )
  }

  agent_name = "${local.name_prefix}-agent"
  brms_name  = "${local.name_prefix}-brms"

  # Cloud Run serves every service on this address, known before the service exists.
  run_domain = "${data.google_project.main.number}.${var.region}.run.app"
  agent_url  = "https://${lookup(local.domains, "agent", "${local.agent_name}-${local.run_domain}")}"
  brms_url   = "https://${lookup(local.domains, "brms", "${local.brms_name}-${local.run_domain}")}"
}

data "google_project" "main" {
  project_id = var.project_id
}

resource "google_project_service" "main" {
  for_each = toset(local.apis)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Suffix for names that are global or can't be reused after deletion.
resource "random_id" "suffix" {
  byte_length = 4
}

resource "google_service_account" "agent" {
  count = local.create_agent ? 1 : 0

  project      = var.project_id
  account_id   = local.agent_name
  display_name = "GoRules Agent"

  depends_on = [google_project_service.main]
}

resource "google_service_account" "brms" {
  count = local.create_brms ? 1 : 0

  project      = var.project_id
  account_id   = local.brms_name
  display_name = "GoRules BRMS"

  depends_on = [google_project_service.main]
}

resource "google_project_iam_member" "brms_vertex" {
  count = local.use_vertex ? 1 : 0

  project = var.project_id
  role    = "roles/aiplatform.user"
  member  = google_service_account.brms[0].member
}

module "agent" {
  source = "./modules/service"
  count  = local.create_agent ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = local.agent_name
  labels                = local.labels
  service_account_email = google_service_account.agent[0].email
  image                 = var.agent.image
  port                  = 8080
  cpu                   = var.agent.cpu
  memory                = var.agent.memory
  min_instances         = var.agent.min_instances
  max_instances         = var.agent.max_instances
  cpu_target            = var.agent.cpu_target
  ingress               = local.ingress["agent"]
  secrets               = var.agent.secrets
  notification_channels = var.notification_channels

  env = concat(
    [
      { name = "PROVIDER__TYPE", value = "GCS" },
      { name = "PROVIDER__BUCKET", value = local.bucket_name },
    ],
    var.agent.env
  )

  depends_on = [
    google_project_service.main,
    google_storage_bucket_iam_member.agent,
  ]
}

module "brms" {
  source = "./modules/service"
  count  = local.create_brms ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = local.brms_name
  labels                = local.labels
  service_account_email = google_service_account.brms[0].email
  image                 = var.brms.image
  port                  = 8080
  cpu                   = var.brms.cpu
  memory                = var.brms.memory
  min_instances         = var.brms.min_instances
  max_instances         = var.brms.max_instances
  cpu_target            = var.brms.cpu_target
  ingress               = local.ingress["brms"]
  subnetwork            = local.subnetwork_id
  notification_channels = var.notification_channels

  env = concat(
    [
      { name = "APP_URL", value = local.brms_url },
      { name = "HTTP_PORT", value = "8080" },
      { name = "DB_HOST", value = local.database_host },
      { name = "DB_PORT", value = "5432" },
      { name = "DB_NAME", value = google_sql_database.main[0].name },
      { name = "DB_USER", value = google_sql_user.brms[0].name },
      { name = "DB_SSL_CA", value = base64encode(nonsensitive(google_sql_database_instance.main[0].server_ca_cert[0].cert)) },
      { name = "SECRETS_PROVIDER", value = var.brms.secrets_provider },
    ],
    local.database_iam ? [{ name = "DB_CREDENTIALS_PROVIDER", value = "gcp-iam" }] : [],
    local.use_kms ? [{ name = "SECRETS_GCP_KMS_KEY_NAME", value = local.kms_key_id }] : [],
    local.ai == null ? [] : concat(
      [
        { name = "LLM_PROVIDER", value = local.ai.provider },
        { name = "LLM_MODEL", value = local.ai.model },
        { name = "LLM_TEMPERATURE", value = tostring(local.ai.temperature) },
        { name = "LLM_MAX_OUTPUT_TOKENS", value = tostring(local.ai.max_output_tokens) },
        { name = "LLM_THINKING_LEVEL", value = local.ai.thinking_level },
      ],
      local.ai.context_window == null ? [] : [{ name = "LLM_CONTEXT_WINDOW", value = tostring(local.ai.context_window) }],
      local.ai.provider != "azure-openai" ? [] : [{ name = "LLM_AZURE_RESOURCE_NAME", value = local.ai.azure_resource_name }],
      !local.use_vertex ? [] : [
        { name = "LLM_GCP_PROJECT", value = var.project_id },
        { name = "LLM_GCP_LOCATION", value = coalesce(local.ai.vertex_location, var.region) },
      ]
    ),
    var.brms.env
  )

  secrets = merge(
    {
      LICENSE_KEY   = var.brms.license_key_secret_id
      COOKIE_SECRET = google_secret_manager_secret.generated["cookie-secret"].id
    },
    local.database_iam ? {} : { DB_PASSWORD = google_secret_manager_secret.database_password[0].id },
    local.use_kms ? {} : { SECRETS_MASTER_KEY = google_secret_manager_secret.generated["secrets-master-key"].id },
    try(local.ai.api_key_secret_id, null) == null ? {} : { LLM_API_KEY = local.ai.api_key_secret_id },
    var.brms.secrets
  )

  # Passed apart from the IDs so a new version doesn't touch the access grants.
  secret_versions = merge(
    {
      COOKIE_SECRET = google_secret_manager_secret_version.generated["cookie-secret"].version
    },
    local.database_iam ? {} : { DB_PASSWORD = google_secret_manager_secret_version.database_password[0].version },
    local.use_kms ? {} : { SECRETS_MASTER_KEY = google_secret_manager_secret_version.generated["secrets-master-key"].version }
  )

  depends_on = [
    google_project_service.main,
    google_storage_bucket_iam_member.brms,
    google_kms_crypto_key_iam_member.brms,
    google_project_iam_member.brms_vertex,
    google_project_iam_member.brms_database,
  ]
}
