# T-I09 일부(큐). Lambda 함수는 embedder 이미지가 ECR에 올라간 뒤 lambda.tf로 추가한다.
locals {
  embedder_timeout_seconds = 120
}

resource "aws_sqs_queue" "embed_dlq" {
  name                      = "${local.name}-embed-dlq"
  message_retention_seconds = 1209600 # 14일
}

resource "aws_sqs_queue" "embed" {
  name = "${local.name}-embed"
  # Lambda 제한 시간의 6배 이상
  visibility_timeout_seconds = local.embedder_timeout_seconds * 6

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.embed_dlq.arn
    maxReceiveCount     = 3
  })
}

data "aws_iam_policy_document" "embed_queue" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.embed.arn]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.this["content-raw"].arn]
    }
  }
}

resource "aws_sqs_queue_policy" "embed" {
  queue_url = aws_sqs_queue.embed.id
  policy    = data.aws_iam_policy_document.embed_queue.json
}

resource "aws_s3_bucket_notification" "raw" {
  bucket = aws_s3_bucket.this["content-raw"].id

  queue {
    queue_arn     = aws_sqs_queue.embed.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "raw/"
  }

  depends_on = [aws_sqs_queue_policy.embed]
}
