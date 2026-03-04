output "network_name" {
  description = "VPC network name"
  value       = google_compute_network.main.name
}

output "vm_dc01_private_ip" {
  description = "Private IP of the Domain Controller"
  value       = google_compute_instance.dc01.network_interface[0].network_ip
}

output "vm_dc01_name" {
  description = "Instance name of vm-dc01"
  value       = google_compute_instance.dc01.name
}

output "vm_ddagent_private_ip" {
  description = "Private IP of the member server"
  value       = google_compute_instance.ddagent.network_interface[0].network_ip
}

output "vm_ddagent_name" {
  description = "Instance name of vm-ddagent"
  value       = google_compute_instance.ddagent.name
}

output "next_steps" {
  description = "How to connect and what to do next"
  value       = <<-EOT

    =========================================================
     Infrastructure deployed — Next Steps
    =========================================================

     Connect via Cloud IAP (no public RDP port exposed):

       # Connect to Domain Controller
       gcloud compute start-iap-tunnel ${google_compute_instance.dc01.name} 3389 \
         --local-host-port=localhost:13389 \
         --zone=${google_compute_instance.dc01.zone}
       # Then RDP to localhost:13389  |  User: Administrator

       # Connect to Member Server
       gcloud compute start-iap-tunnel ${google_compute_instance.ddagent.name} 3389 \
         --local-host-port=localhost:13390 \
         --zone=${google_compute_instance.ddagent.zone}
       # Then RDP to localhost:13390  |  User: Administrator

     Step B — Promote Domain Controller on vm-dc01:
       Run: scripts\dc\01-promote-dc.ps1

     Step C — Create svc-datadog on vm-dc01:
       Run: scripts\dc\02-create-ad-user.ps1 -Password "YourSvcPassword"

     Step D — Join vm-ddagent to domain:
       Run: scripts\member\01-join-domain.ps1

     Step E — Assign permissions on vm-ddagent:
       Run: scripts\member\02-set-local-permissions.ps1

     Step F — Install Datadog Agent on vm-ddagent:
       Run: scripts\member\03-install-agent.ps1 -ApiKey "YOUR_API_KEY"

     Destroy when done:
       terraform destroy
    =========================================================
  EOT
}
