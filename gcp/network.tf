locals {
  create_network = local.create_brms && var.network.network_id == null
  network_id     = local.create_network ? google_compute_network.main[0].id : var.network.network_id
  subnetwork_id  = local.create_network ? google_compute_subnetwork.main[0].id : var.network.subnetwork_id
}

resource "google_compute_network" "main" {
  count = local.create_network ? 1 : 0

  project                 = var.project_id
  name                    = local.name_prefix
  auto_create_subnetworks = false

  depends_on = [google_project_service.main]
}

resource "google_compute_subnetwork" "main" {
  count = local.create_network ? 1 : 0

  project                  = var.project_id
  name                     = local.name_prefix
  region                   = var.region
  network                  = google_compute_network.main[0].id
  ip_cidr_range            = var.network.cidr
  private_ip_google_access = true
}

# Lets Cloud SQL create its Private Service Connect endpoint in the subnet.
# A network takes one policy per region, so an existing network brings its own.
resource "google_network_connectivity_service_connection_policy" "sql" {
  count = local.create_network ? 1 : 0

  project       = var.project_id
  name          = "${local.name_prefix}-sql"
  location      = var.region
  service_class = "google-cloud-sql"
  network       = google_compute_network.main[0].id
  labels        = local.labels

  psc_config {
    subnetworks = [google_compute_subnetwork.main[0].id]
  }
}
