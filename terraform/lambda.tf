# T-I09 임베딩 Lambda: S3(raw/) → SQS → 이 함수 → 청킹·임베딩 → RDS.
# 코드는 lms_backend(app/ai/rag/lambda_handler.py, Dockerfile.embedder)에 있다.
locals {
  # 함수를 처음 만들 때만 쓰는 태그. 이후 이미지는 lms_backend release가 바꾼다(아래 ignore_changes).
  embedder_initial_tag = "94c0f2c"
}

data "aws_iam_policy_document" "embedder_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "embedder" {
  name               = local.embedder_function_name
  assume_role_policy = data.aws_iam_policy_document.embedder_trust.json
}

# VPC 네트워크 인터페이스와 로그 쓰기
resource "aws_iam_role_policy_attachment" "embedder_vpc" {
  role       = aws_iam_role.embedder.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

data "aws_iam_policy_document" "embedder" {
  statement {
    actions   = ["s3:GetObject", "s3:GetObjectVersion"] # 원본을 버전 ID로 읽는다
    resources = ["${aws_s3_bucket.this["content-raw"].arn}/raw/*"]
  }
  statement {
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
    resources = [aws_sqs_queue.embed.arn]
  }
  statement {
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      aws_secretsmanager_secret.this["lms/db"].arn,
      aws_secretsmanager_secret.this["lms/openai"].arn,
    ]
  }
}

resource "aws_iam_role_policy" "embedder" {
  name   = "embedder"
  role   = aws_iam_role.embedder.id
  policy = data.aws_iam_policy_document.embedder.json
}

resource "aws_cloudwatch_log_group" "embedder" {
  name              = "/aws/lambda/${local.embedder_function_name}"
  retention_in_days = 7
}

resource "aws_lambda_function" "embedder" {
  function_name = local.embedder_function_name
  role          = aws_iam_role.embedder.arn
  package_type  = "Image"
  image_uri     = "${aws_ecr_repository.this["embedder"].repository_url}:${local.embedder_initial_tag}"
  timeout       = local.embedder_timeout_seconds
  memory_size   = 1024

  vpc_config {
    subnet_ids         = module.vpc.private_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  # DB 접속 정보와 OpenAI 키는 함수가 비밀값에서 읽는다. 임베딩 모델과 차원은 charts/lms의 backendEnv와 같아야 검색된다.
  environment {
    variables = {
      DB_SECRET_ARN           = aws_secretsmanager_secret.this["lms/db"].arn
      OPENAI_SECRET_ARN       = aws_secretsmanager_secret.this["lms/openai"].arn
      PGOPTIONS               = "-c search_path=lms_mvp,public"
      LMS_EMBEDDING_MODEL     = "text-embedding-3-large"
      LMS_EMBEDDING_DIMENSION = "1536"
    }
  }

  lifecycle {
    ignore_changes = [image_uri]
  }

  depends_on = [
    aws_cloudwatch_log_group.embedder,
    aws_iam_role_policy.embedder,
    aws_iam_role_policy_attachment.embedder_vpc,
  ]
}

resource "aws_lambda_event_source_mapping" "embedder" {
  event_source_arn = aws_sqs_queue.embed.arn
  function_name    = aws_lambda_function.embedder.arn
  batch_size       = 1 # 한 문서의 실패가 다른 문서를 재시도시키지 않게 한다

  scaling_config {
    maximum_concurrency = 2 # 계정의 동시 실행 한도가 10이다
  }
}
