output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR block of the VPC, for security group rules that allow traffic from inside the VPC."
  value       = aws_vpc.this.cidr_block
}

output "private_subnet_ids" {
  description = "IDs of the two private subnets, in the same order as availability_zones."
  value       = [for az in local.availability_zones : aws_subnet.private[az].id]
}

output "availability_zones" {
  description = "Availability zones of the private subnets, in the same order as private_subnet_ids."
  value       = local.availability_zones
}

output "private_route_table_id" {
  description = "ID of the private route table (local route only)."
  value       = aws_route_table.private.id
}
