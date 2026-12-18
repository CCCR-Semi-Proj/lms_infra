# T-I02 네트워크
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = local.name
  cidr = var.vpc_cidr
  azs  = var.azs

  public_subnets   = var.public_subnets
  private_subnets  = var.app_subnets
  database_subnets = var.data_subnets

  # NAT는 2a에 1개만 두고 모든 앱 서브넷이 공유한다(비용 우선, 영향도는 README에 기록).
  enable_nat_gateway = true
  single_nat_gateway = true

  enable_dns_hostnames    = true
  enable_dns_support      = true
  map_public_ip_on_launch = false

  # 데이터 서브넷: DB 서브넷 그룹 + 인터넷 경로 없는 별도 라우트 테이블
  create_database_subnet_group       = true
  create_database_subnet_route_table = true

  public_subnet_tags  = { "kubernetes.io/role/elb" = "1" }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = "1" }
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc.private_route_table_ids

  tags = { Name = "${local.name}-s3" }
}

resource "aws_security_group" "lambda" {
  name        = "${local.name}-lambda"
  description = "embedder Lambda (outbound only)"
  vpc_id      = module.vpc.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
