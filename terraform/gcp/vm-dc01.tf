# ─────────────────────────────────────────────────────────────
# COMPUTE INSTANCE — Domain Controller (vm-dc01)
# ─────────────────────────────────────────────────────────────
resource "google_compute_instance" "dc01" {
  name         = "vm-dc01-${var.prefix}"
  machine_type = var.vm_size
  zone         = "${var.region}-a"

  tags   = ["servers", "domain-controller"]
  labels = local.common_labels

  boot_disk {
    initialize_params {
      image = "windows-cloud/windows-2022"
      size  = 128
      type  = "pd-ssd"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.servers.id
    network_ip = var.dc_private_ip

    # Access via IAP — no need for a static external IP in production,
    # but ephemeral is needed for initial Windows setup and outbound
    access_config {}
  }

  metadata = {
    windows-startup-script-ps1 = "net user Administrator \"${var.admin_password}\""
  }
}
