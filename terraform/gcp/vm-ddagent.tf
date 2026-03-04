# ─────────────────────────────────────────────────────────────
# DNS POLICY — Member server resolves through Domain Controller
# ─────────────────────────────────────────────────────────────
resource "google_dns_policy" "dc_dns" {
  name                      = "dns-policy-${var.prefix}"
  enable_inbound_forwarding = false

  networks {
    network_url = google_compute_network.main.id
  }

  alternative_name_server_config {
    target_name_servers {
      ipv4_address    = var.dc_private_ip
      forwarding_path = "private"
    }
  }
}

# ─────────────────────────────────────────────────────────────
# COMPUTE INSTANCE — Member Server / Datadog Agent (vm-ddagent)
# ─────────────────────────────────────────────────────────────
resource "google_compute_instance" "ddagent" {
  name         = "vm-ddagent-${var.prefix}"
  machine_type = var.vm_size
  zone         = "${var.region}-a"

  tags   = ["servers", "member-server"]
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
    network_ip = var.member_private_ip
    access_config {}
  }

  metadata = {
    windows-startup-script-ps1 = "net user Administrator \"${var.admin_password}\""
  }
}
