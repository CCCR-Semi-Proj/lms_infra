terraform {
  # S3 backend의 use_lockfile(네이티브 잠금)은 Terraform 1.10 이상에서 쓸 수 있다.
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # 사용할 terraform-aws-modules 버전의 요구 사항에 맞춰 조정한다.
      version = ">= 6.0, < 7.0"
    }
  }
}
