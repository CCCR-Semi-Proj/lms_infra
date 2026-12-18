# T-I03 GitHub Actions → AWS (OIDC). 저장소별로 자기 ECR 저장소에만 push할 수 있다.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # 최신 provider에서는 생략 가능하지만, 요구하는 버전을 위해 GitHub 공개 지문을 넣어 둔다.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

locals {
  github_repos = {
    lms_frontend = ["web"]
    lms_backend  = ["api", "mcp", "embedder"]
    lms_infra    = ["litellm"]
  }
  embedder_function_name = "${local.name}-embedder"
}

data "aws_iam_policy_document" "github_trust" {
  for_each = local.github_repos

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_org}/${each.key}:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "github_push" {
  for_each = local.github_repos

  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [for r in each.value : aws_ecr_repository.this[r].arn]
  }

  # 백엔드만 embedder Lambda 이미지 갱신 권한
  dynamic "statement" {
    for_each = contains(each.value, "embedder") ? [1] : []
    content {
      actions   = ["lambda:UpdateFunctionCode", "lambda:GetFunction"]
      resources = ["arn:aws:lambda:${var.region}:${local.account_id}:function:${local.embedder_function_name}"]
    }
  }
}

resource "aws_iam_role" "github" {
  for_each           = local.github_repos
  name               = "${local.name}-gha-${replace(each.key, "_", "-")}"
  assume_role_policy = data.aws_iam_policy_document.github_trust[each.key].json
}

resource "aws_iam_role_policy" "github" {
  for_each = local.github_repos
  name     = "ecr-push"
  role     = aws_iam_role.github[each.key].id
  policy   = data.aws_iam_policy_document.github_push[each.key].json
}
