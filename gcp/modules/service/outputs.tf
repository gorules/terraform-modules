output "name" {
  description = "Cloud Run service name."
  value       = google_cloud_run_v2_service.main.name
}

output "urls" {
  description = "All addresses Cloud Run serves the service on."
  value       = google_cloud_run_v2_service.main.urls
}
