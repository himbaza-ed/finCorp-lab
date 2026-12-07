# vpc

A small private network for FinCorp's database: one VPC, two private subnets in two
availability zones, and one route table. The root module calls it twice, once in the primary
region for the live database and once in the DR region so a restore has somewhere to land.

## No NAT gateway, no internet gateway (a decision, not an omission)

This VPC has **no internet gateway and no NAT gateway**, so nothing in it can reach the
internet and nothing on the internet can reach it. The route table holds only the implicit
`local` route.

That is deliberate:

- **Nothing here needs egress.** RDS does not need outbound internet access to run, take
  backups or be restored; AWS Backup and RDS snapshots work through the AWS control plane.
- **The pipeline runs outside the VPC.** CodeBuild uses AWS-managed networking to reach
  GitHub, CodeArtifact and ECR, so it does not need a NAT gateway either.
- **A NAT gateway is a standing monthly charge.** It bills per hour whether or not anything
  uses it, plus per GB processed, and the DR copy of this VPC would need its own. On a shared
  lab account that is cost with no benefit.

If something inside the VPC later needs AWS APIs, add **VPC endpoints** for just those services
before reaching for a NAT gateway.

## What it creates

| Resource | Notes |
|---|---|
| `aws_vpc` | DNS support and DNS hostnames on, so RDS endpoint names resolve |
| `aws_default_security_group` | Takes over the default security group and leaves it with **no rules** |
| `aws_subnet` × 2 | Private (`map_public_ip_on_launch = false`), one per availability zone |
| `aws_route_table` + 2 associations | Local route only |

Subnet CIDRs are carved from `cidr_block` with `cidrsubnet(cidr_block, subnet_newbits, index)`.
A `/16` VPC with the default `subnet_newbits = 8` gives `x.y.0.0/24` and `x.y.1.0/24`.

## Usage

```hcl
module "vpc" {
  source = "./modules/vpc"

  name       = "fincorp-lab-primary"
  cidr_block = "10.40.0.0/16"
}

module "vpc_dr" {
  source    = "./modules/vpc"
  providers = { aws = aws.dr }

  name       = "fincorp-lab-dr"
  cidr_block = "10.41.0.0/16"
}
```

## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:---:|
| `name` | VPC name; prefixes the Name tags of its subnets and route table | `string` | n/a | yes |
| `cidr_block` | VPC CIDR, prefix `/16` to `/24` | `string` | n/a | yes |
| `subnet_newbits` | Bits added to the VPC prefix per subnet | `number` | `8` | no |
| `availability_zones` | Exactly two AZ names; null picks the first two available | `list(string)` | `null` | no |
| `tags` | Tags for every taggable resource, on top of provider `default_tags` | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `vpc_id` | VPC ID |
| `vpc_cidr_block` | VPC CIDR, for "allow from inside the VPC" rules |
| `private_subnet_ids` | The two private subnet IDs, ordered like `availability_zones` |
| `availability_zones` | The two AZs used |
| `private_route_table_id` | Private route table ID |

## Notes

- With `availability_zones = null`, the zones come from the `aws_availability_zones` data
  source, which reads the region at plan time. Pin them if you need the same zones every run.
- The `rds` module needs subnets in at least two availability zones; this module always
  creates exactly two.
