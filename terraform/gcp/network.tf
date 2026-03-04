# ─────────────────────────────────────────────────────────────
# VPC NETWORK
# ─────────────────────────────────────────────────────────────
resource "google_compute_network" "main" {
  name                    = "vpc-${var.prefix}"
  auto_create_subnetworks = false
}

# ─────────────────────────────────────────────────────────────
# SUBNET — servers (DC + member server)
# ─────────────────────────────────────────────────────────────
resource "google_compute_subnetwork" "servers" {
  name          = "snet-servers-${var.prefix}"
  ip_cidr_range = "10.0.1.0/24"
  region        = var.region
  network       = google_compute_network.main.id
}

# ─────────────────────────────────────────────────────────────
# FIREWALL — internal traffic between VMs
# ─────────────────────────────────────────────────────────────
resource "google_compute_firewall" "internal" {
  name    = "fw-internal-${var.prefix}"
  network = google_compute_network.main.name

  allow { protocol = "all" }

  source_ranges = ["10.0.1.0/24"]
  description   = "Allow all internal traffic between VMs"
}

# ─────────────────────────────────────────────────────────────
# FIREWALL — IAP RDP (Identity-Aware Proxy)
# Equivalent to Azure Bastion — no public RDP port exposed
# ─────────────────────────────────────────────────────────────
resource "google_compute_firewall" "iap_rdp" {
  name    = "fw-iap-rdp-${var.prefix}"
  network = google_compute_network.main.name

  allow {
    protocol = "tcp"
    ports    = ["3389"]
  }

  # Google IAP IP range (fixed)
  source_ranges = ["35.235.240.0/20"]
  description   = "Allow RDP only via Identity-Aware Proxy"
}

# ─────────────────────────────────────────────────────────────
# FIREWALL — outbound HTTPS (Datadog agent)
# ─────────────────────────────────────────────────────────────
resource "google_compute_firewall" "egress_https" {
  name      = "fw-egress-https-${var.prefix}"
  network   = google_compute_network.main.name
  direction = "EGRESS"

  allow {
    protocol = "tcp"
    ports    = ["443", "80"]
  }

  destination_ranges = ["0.0.0.0/0"]
  description        = "Allow HTTPS/HTTP outbound for Datadog agent and Windows Update"
}

# ─────────────────────────────────────────────────────────────
# CLOUD ROUTER + NAT — outbound internet for instances
# without public IP (optional: remove if using external IPs)
# ─────────────────────────────────────────────────────────────
resource "google_compute_router" "main" {
  name    = "router-${var.prefix}"
  region  = var.region
  network = google_compute_network.main.id
}

resource "google_compute_router_nat" "main" {
  name                               = "nat-${var.prefix}"
  router                             = google_compute_router.main.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}
