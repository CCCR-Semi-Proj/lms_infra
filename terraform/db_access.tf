# 팀원이 자기 PC에서 RDS에 접속하는 SSM 터널. 접속 방법은 docs/db-access.md
# 새 서버 없이 EKS 노드를 거친다(RDS 보안 그룹이 이미 노드를 허용한다). RDS는 공개하지 않는다.

# 목적지를 RDS 5432로 고정한다. AWS 기본 문서(AWS-StartPortForwardingSessionToRemoteHost)는 목적지를
# 마음대로 정할 수 있어 노드가 닿는 모든 곳이 열리므로 허용하지 않는다.
resource "aws_ssm_document" "db_tunnel" {
  name            = "${local.name}-db-tunnel"
  document_type   = "Session"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "1.0"
    description   = "RDS port forwarding (fixed destination)"
    sessionType   = "Port"
    parameters = {
      localPortNumber = {
        type           = "String"
        description    = "Port on the local machine"
        allowedPattern = "^[1-9][0-9]{3,4}$"
        default        = "15432"
      }
    }
    properties = {
      type            = "LocalPortForwarding"
      host            = aws_db_instance.main.address
      portNumber      = "5432"
      localPortNumber = "{{ localPortNumber }}"
    }
  })
}

data "aws_iam_policy_document" "db_tunnel" {
  statement {
    sid       = "TunnelDocumentOnly"
    actions   = ["ssm:StartSession"]
    resources = [aws_ssm_document.db_tunnel.arn]
  }

  statement {
    sid       = "ThroughClusterNodes"
    actions   = ["ssm:StartSession"]
    resources = ["arn:aws:ec2:${var.region}:${local.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/eks:cluster-name"
      values   = [module.eks.cluster_name]
    }
  }

  statement {
    sid       = "OwnSessions"
    actions   = ["ssm:TerminateSession", "ssm:ResumeSession", "ssmmessages:OpenDataChannel"]
    resources = ["arn:aws:ssm:*:*:session/*"]
    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/aws:ssmmessages:session-id"
      values   = ["$${aws:userid}"]
    }
  }

  # 노드가 바뀌면 인스턴스 ID도 바뀌므로 목록을 조회할 수 있어야 한다(리소스 단위 제한이 없는 작업)
  statement {
    sid       = "FindNode"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }
}

resource "aws_iam_group" "db_editors" {
  name = "${local.name}-db-editors"
}

resource "aws_iam_group_policy" "db_tunnel" {
  name   = "db-tunnel"
  group  = aws_iam_group.db_editors.name
  policy = data.aws_iam_policy_document.db_tunnel.json
}

# 액세스 키는 state에 남지 않게 콘솔에서 만든다. force_destroy는 그 키까지 함께 지우기 위한 것
resource "aws_iam_user" "db_editor" {
  for_each      = var.db_editors
  name          = "${local.name}-db-${each.key}"
  force_destroy = true
}

resource "aws_iam_user_group_membership" "db_editor" {
  for_each = var.db_editors
  user     = aws_iam_user.db_editor[each.key].name
  groups   = [aws_iam_group.db_editors.name]
}
