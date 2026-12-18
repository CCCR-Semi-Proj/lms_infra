data "aws_caller_identity" "current" {}

locals {
  name       = "lms-${var.team}"
  account_id = data.aws_caller_identity.current.account_id
}
