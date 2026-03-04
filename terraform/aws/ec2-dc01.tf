# ─────────────────────────────────────────────────────────────
# AMI — Windows Server 2022 (latest, from AWS)
# ─────────────────────────────────────────────────────────────
data "aws_ami" "windows_2022" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["Windows_Server-2022-English-Full-Base-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ─────────────────────────────────────────────────────────────
# EC2 — Domain Controller (vm-dc01)
# ─────────────────────────────────────────────────────────────
resource "aws_instance" "dc01" {
  ami                         = data.aws_ami.windows_2022.id
  instance_type               = var.vm_size
  subnet_id                   = aws_subnet.servers.id
  private_ip                  = var.dc_private_ip
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  vpc_security_group_ids      = [aws_security_group.servers.id]
  associate_public_ip_address = true  # Required for SSM agent connectivity

  root_block_device {
    volume_size           = 128
    volume_type           = "gp3"
    delete_on_termination = true
  }

  # Set administrator password via user_data
  user_data = base64encode(<<-EOF
    <powershell>
    net user Administrator "${var.admin_password}"
    </powershell>
  EOF
  )

  tags = merge(local.common_tags, {
    Name = "vm-dc01-${var.prefix}"
    role = "domain-controller"
  })
}
