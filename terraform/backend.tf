# 값은 backend.hcl로 주입한다: terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {}
}
