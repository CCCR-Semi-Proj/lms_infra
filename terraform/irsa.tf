# T-I04 IRSA 역할. 신뢰 조건은 네임스페이스:서비스 계정으로 한정한다.
# 서비스 계정 이름은 Helm values의 serviceAccount.name과 같아야 한다.
locals {
  irsa = {
    "alb-controller"   = { namespace = "kube-system", sa = "aws-load-balancer-controller" }
    "ebs-csi"          = { namespace = "kube-system", sa = "ebs-csi-controller-sa" }
    "external-secrets" = { namespace = "external-secrets", sa = "external-secrets" }
    "api"              = { namespace = "lms", sa = "api" }
    "litellm"          = { namespace = "lms", sa = "litellm" }
    "fluent-bit"       = { namespace = "monitoring", sa = "fluent-bit" }
    "grafana"          = { namespace = "monitoring", sa = "grafana" }
  }
}

data "aws_iam_policy_document" "irsa_trust" {
  for_each = local.irsa

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider}:sub"
      values   = ["system:serviceaccount:${each.value.namespace}:${each.value.sa}"]
    }
    condition {
      test     = "StringEquals"
      variable = "${module.eks.oidc_provider}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "irsa" {
  for_each           = local.irsa
  name               = "${local.name}-irsa-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.irsa_trust[each.key].json
}

# ---- AWS 관리형 정책 ----
resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.irsa["ebs-csi"].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

resource "aws_iam_role_policy_attachment" "grafana" {
  role       = aws_iam_role.irsa["grafana"].name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess"
}

# ---- ALB Controller: 공식 정책 파일(policies/README.md 참고) ----
resource "aws_iam_role_policy" "alb_controller" {
  name   = "alb-controller"
  role   = aws_iam_role.irsa["alb-controller"].id
  policy = file("${path.module}/policies/aws-load-balancer-controller.json")
}

# ---- External Secrets: lms/* 비밀값 읽기 ----
data "aws_iam_policy_document" "external_secrets" {
  statement {
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
    ]
    resources = ["arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:lms/*"]
  }
}

resource "aws_iam_role_policy" "external_secrets" {
  name   = "read-lms-secrets"
  role   = aws_iam_role.irsa["external-secrets"].id
  policy = data.aws_iam_policy_document.external_secrets.json
}

# ---- api: 질문 임베딩, 콘텐츠 읽기, 업로드 ----
data "aws_iam_policy_document" "api" {
  statement {
    actions   = ["bedrock:InvokeModel"]
    resources = var.bedrock_resource_arns
  }
  statement {
    actions = ["s3:GetObject", "s3:PutObject"]
    resources = [
      "${aws_s3_bucket.this["content-raw"].arn}/*",
      "${aws_s3_bucket.this["content-processed"].arn}/*",
    ]
  }
  # 업로드 API: 버전 관리가 켜졌는지 확인하고, DB 저장에 실패하면 방금 올린 버전을 지운다
  statement {
    actions   = ["s3:GetBucketVersioning"]
    resources = [aws_s3_bucket.this["content-raw"].arn]
  }
  statement {
    actions   = ["s3:DeleteObjectVersion"]
    resources = ["${aws_s3_bucket.this["content-raw"].arn}/raw/*"]
  }
  statement {
    actions = ["s3:ListBucket"]
    resources = [
      aws_s3_bucket.this["content-raw"].arn,
      aws_s3_bucket.this["content-processed"].arn,
    ]
  }
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.embed.arn] # 관리자 재처리
  }
}

resource "aws_iam_role_policy" "api" {
  name   = "api"
  role   = aws_iam_role.irsa["api"].id
  policy = data.aws_iam_policy_document.api.json
}

# ---- LiteLLM: 생성 모델 호출 ----
data "aws_iam_policy_document" "litellm" {
  statement {
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
    ]
    resources = var.bedrock_resource_arns
  }
}

resource "aws_iam_role_policy" "litellm" {
  name   = "bedrock-invoke"
  role   = aws_iam_role.irsa["litellm"].id
  policy = data.aws_iam_policy_document.litellm.json
}

# ---- Fluent Bit: CloudWatch Logs + S3 로그 아카이브 ----
data "aws_iam_policy_document" "fluent_bit" {
  statement {
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = ["arn:aws:logs:${var.region}:${local.account_id}:log-group:/lms/*"]
  }
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.this["logs-archive"].arn}/*"]
  }
}

resource "aws_iam_role_policy" "fluent_bit" {
  name   = "logs"
  role   = aws_iam_role.irsa["fluent-bit"].id
  policy = data.aws_iam_policy_document.fluent_bit.json
}
