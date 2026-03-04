output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "vm_dc01_private_ip" {
  description = "Private IP of the Domain Controller"
  value       = aws_instance.dc01.private_ip
}

output "vm_dc01_instance_id" {
  description = "Instance ID of vm-dc01 (use for SSM Fleet Manager)"
  value       = aws_instance.dc01.id
}

output "vm_ddagent_private_ip" {
  description = "Private IP of the member server"
  value       = aws_instance.ddagent.private_ip
}

output "vm_ddagent_instance_id" {
  description = "Instance ID of vm-ddagent (use for SSM Fleet Manager)"
  value       = aws_instance.ddagent.id
}

output "next_steps" {
  description = "How to connect and what to do next"
  value       = <<-EOT

    =========================================================
     Infrastructure deployed — Next Steps
    =========================================================

     Connect via AWS Systems Manager Fleet Manager (no RDP port needed):
       1. AWS Console → Systems Manager → Fleet Manager
       2. Select instance: ${aws_instance.dc01.id} (vm-dc01)
       3. Node actions → Connect → RDP
       4. Username: Administrator
       5. Password: (value of admin_password in terraform.tfvars)

     Step B — Promote Domain Controller on vm-dc01:
       Run: scripts\dc\01-promote-dc.ps1

     Step C — Create svc-datadog on vm-dc01:
       Run: scripts\dc\02-create-ad-user.ps1 -Password "YourSvcPassword"

     Step D — Join vm-ddagent to domain:
       Connect to ${aws_instance.ddagent.id} via Fleet Manager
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
