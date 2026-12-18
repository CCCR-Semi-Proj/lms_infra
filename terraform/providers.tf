provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "lms-${var.team}"
      Owner   = var.owner
      Env     = "aws"
    }
  }
}
