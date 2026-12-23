# T-I04 EKS. 애드온 중 ALB Controller·External Secrets는 Argo CD가 설치한다.
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = local.name
  kubernetes_version = var.eks_version

  endpoint_public_access       = true
  endpoint_private_access      = true
  endpoint_public_access_cidrs = var.admin_cidrs

  # apply한 IAM 주체에 클러스터 관리자 권한
  enable_cluster_creator_admin_permissions = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  addons = {
    vpc-cni = {
      before_compute = true
    }
    kube-proxy = {}
    coredns    = {}
    aws-ebs-csi-driver = {
      service_account_role_arn = aws_iam_role.irsa["ebs-csi"].arn
    }
  }

  eks_managed_node_groups = {
    default = {
      ami_type = "AL2023_x86_64_STANDARD"
      # 새 AMI가 나올 때마다 노드가 교체되지 않게 현재 릴리스로 고정한다. 올릴 때는 이 값만 바꾼다.
      ami_release_version            = "1.37.3-20261216"
      use_latest_ami_release_version = false
      instance_types                 = [var.node_instance_type]
      min_size                       = 2
      max_size                       = 3
      desired_size                   = 2
      # 팀원 DB 터널(db_access.tf)이 노드를 거친다
      iam_role_additional_policies = {
        ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }
    }
  }
}
