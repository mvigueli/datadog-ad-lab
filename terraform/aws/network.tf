# ─────────────────────────────────────────────────────────────
# VPC
# ─────────────────────────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, { Name = "vpc-${var.prefix}" })
}

# ─────────────────────────────────────────────────────────────
# INTERNET GATEWAY
# ─────────────────────────────────────────────────────────────
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "igw-${var.prefix}" })
}

# ─────────────────────────────────────────────────────────────
# SUBNET — servers (DC + member server)
# ─────────────────────────────────────────────────────────────
resource "aws_subnet" "servers" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "${var.region}a"

  tags = merge(local.common_tags, { Name = "snet-servers-${var.prefix}" })
}

# ─────────────────────────────────────────────────────────────
# ROUTE TABLE
# ─────────────────────────────────────────────────────────────
resource "aws_route_table" "main" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(local.common_tags, { Name = "rt-${var.prefix}" })
}

resource "aws_route_table_association" "servers" {
  subnet_id      = aws_subnet.servers.id
  route_table_id = aws_route_table.main.id
}

# ─────────────────────────────────────────────────────────────
# SECURITY GROUP
# NO inbound RDP from internet — access via SSM Fleet Manager
# ─────────────────────────────────────────────────────────────
resource "aws_security_group" "servers" {
  name        = "sg-servers-${var.prefix}"
  description = "Internal VM traffic only — RDP via SSM Fleet Manager"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["10.0.1.0/24"]
    description = "Internal communication between VMs"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "All outbound (Datadog agent + Windows Update + SSM)"
  }

  tags = merge(local.common_tags, { Name = "sg-servers-${var.prefix}" })
}

# ─────────────────────────────────────────────────────────────
# IAM ROLE — SSM access (equivalent to Azure Bastion)
# ─────────────────────────────────────────────────────────────
resource "aws_iam_role" "ssm" {
  name = "role-ssm-${var.prefix}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name = "profile-ssm-${var.prefix}"
  role = aws_iam_role.ssm.name
}
