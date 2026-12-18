# T-I09 일부(버킷). 새 버킷은 기본으로 SSE-S3 암호화가 적용된다.
locals {
  buckets = ["content-raw", "content-processed", "logs-archive"]
}

resource "aws_s3_bucket" "this" {
  for_each      = toset(local.buckets)
  bucket        = "${local.name}-${each.key}"
  force_destroy = true # 발표 후 삭제용
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = aws_s3_bucket.this
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "raw" {
  bucket = aws_s3_bucket.this["content-raw"].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.this["logs-archive"].id

  rule {
    id     = "expire-30d"
    status = "Enabled"
    filter {}
    expiration {
      days = 30
    }
  }
}
