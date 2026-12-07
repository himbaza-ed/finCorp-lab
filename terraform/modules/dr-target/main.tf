################################################################################
# Destination backup vault
#
# Receives the cross-region copy of every recovery point from the primary
# region's backup plan (backup-dr module's destination_vault_arn).
################################################################################

resource "aws_backup_vault" "this" {
  name          = var.vault_name
  kms_key_arn   = var.kms_key_arn
  force_destroy = var.vault_force_destroy

  tags = var.tags
}

################################################################################
# Restore landing zone
#
# A restore in this region needs a DB subnet group and a security group to
# place the new instance in. Creating them ahead of time keeps the DR drill to
# a single restore call, inside the brief's 30-minute target.
################################################################################

resource "aws_db_subnet_group" "restore" {
  name        = "${var.name}-restore"
  description = "Subnets for restoring the database in the DR region."
  subnet_ids  = var.subnet_ids

  tags = merge(var.tags, {
    Name = "${var.name}-restore"
  })
}

resource "aws_security_group" "restore" {
  name_prefix = "${var.name}-restore-"
  description = "Access to a database restored in the DR region."
  vpc_id      = var.vpc_id

  tags = merge(var.tags, {
    Name = "${var.name}-restore"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "restore" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.restore.id
  description       = "DB access from ${each.value}"
  ip_protocol       = "tcp"
  from_port         = var.db_port
  to_port           = var.db_port
  cidr_ipv4         = each.value

  tags = merge(var.tags, {
    Name = "${var.name}-restore-ingress-${each.value}"
  })
}
