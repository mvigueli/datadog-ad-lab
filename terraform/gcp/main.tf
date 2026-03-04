terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = "${var.region}-a"
}

locals {
  common_labels = {
    project     = "datadog-ad-lab"
    environment = "lab"
    managed-by  = "terraform"
  }
}
