variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-east1"
}

variable "prefix" {
  description = "Prefix for resource names (no spaces, max 6 chars)"
  type        = string
  default     = "ddlab"
}

variable "admin_password" {
  description = "Administrator password for Windows VMs (min 12 chars, complexity required)"
  type        = string
  sensitive   = true
}

variable "vm_size" {
  description = "GCP machine type (e2-medium = 2vCPU / 4GB RAM)"
  type        = string
  default     = "e2-medium"
}

variable "domain_name" {
  description = "Active Directory domain FQDN"
  type        = string
  default     = "ddlab.local"
}

variable "domain_netbios" {
  description = "Active Directory NetBIOS name (uppercase, max 15 chars)"
  type        = string
  default     = "DDLAB"
}

variable "dc_private_ip" {
  description = "Static private IP for the Domain Controller"
  type        = string
  default     = "10.0.1.4"
}

variable "member_private_ip" {
  description = "Static private IP for the member server (Datadog Agent)"
  type        = string
  default     = "10.0.1.5"
}
