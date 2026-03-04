# ─────────────────────────────────────────────────────────────
# EC2 — Member Server / Datadog Agent (vm-ddagent)
# DNS points to DC at var.dc_private_ip
# ─────────────────────────────────────────────────────────────
resource "aws_instance" "ddagent" {
  ami                         = data.aws_ami.windows_2022.id
  instance_type               = var.vm_size
  subnet_id                   = aws_subnet.servers.id
  private_ip                  = var.member_private_ip
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  vpc_security_group_ids      = [aws_security_group.servers.id]
  associate_public_ip_address = true  # Required for SSM agent connectivity

  root_block_device {
    volume_size           = 128
    volume_type           = "gp3"
    delete_on_termination = true
  }

  # Set administrator password and configure DNS to point to DC
  user_data = base64encode(<<-EOF
    <powershell>
    net user Administrator "${var.admin_password}"

    # Point DNS to Domain Controller (required for domain join)
    $adapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
    Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex `
      -ServerAddresses "${var.dc_private_ip}", "169.254.169.253"
    </powershell>
  EOF
  )

  tags = merge(local.common_tags, {
    Name = "vm-ddagent-${var.prefix}"
    role = "member-server-datadog-agent"
  })
}
