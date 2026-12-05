data "aws_availability_zones" "available" {
  state = "available"

  # Skip Local Zones and Wavelength Zones, which need opting in.
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  availability_zones = var.availability_zones != null ? var.availability_zones : slice(data.aws_availability_zones.available.names, 0, 2)

  # AZ name -> index, which also picks each subnet's CIDR block.
  subnet_index = { for i, az in local.availability_zones : az => i }
}

################################################################################
# VPC
################################################################################

resource "aws_vpc" "this" {
  cidr_block = var.cidr_block

  # RDS endpoints are DNS names; both settings are needed to resolve them in the VPC.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, {
    Name = var.name
  })

  lifecycle {
    precondition {
      condition     = tonumber(split("/", var.cidr_block)[1]) + var.subnet_newbits <= 28
      error_message = "cidr_block prefix plus subnet_newbits must be at most 28: AWS subnets can be no smaller than /28."
    }
  }
}

# Take over the VPC's default security group and leave it with no rules, so
# anything launched without an explicit security group gets no access at all.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-default-deny"
  })
}

################################################################################
# Private subnets
#
# No internet gateway and no NAT gateway: see README.md.
################################################################################

resource "aws_subnet" "private" {
  for_each = local.subnet_index

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = cidrsubnet(var.cidr_block, var.subnet_newbits, each.value)
  map_public_ip_on_launch = false

  tags = merge(var.tags, {
    Name = "${var.name}-private-${each.key}"
    Tier = "private"
  })
}

# Holds only the implicit local route: traffic stays inside the VPC.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, {
    Name = "${var.name}-private"
  })
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}
