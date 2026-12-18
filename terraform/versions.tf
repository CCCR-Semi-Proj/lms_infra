terraform {
  # S3 backend의 use_lockfile(네이티브 잠금)은 Terraform 1.10 이상에서 쓸 수 있다.
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # eks 모듈 v21이 AWS provider 6.x를 요구한다.
      version = ">= 6.0, < 7.0"
    }
  }
}
