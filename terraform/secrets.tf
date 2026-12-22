# T-I05 비밀값 항목. 값은 Terraform에 넣지 않고 CLI로 넣는다(명령어 모음 참고).
locals {
  secret_names = [
    "lms/db",
    "lms/db-migrator",
    "lms/db-litellm",
    "lms/db-grafana",
    "lms/openai",
    "lms/litellm",
    "lms/slack",
    "lms/auth",
    "lms/demo-seed",     # 데모 계정 비밀번호 JSON(INFRA-05)
    "lms/grafana-admin", # {"admin-user","admin-password"}(INFRA-10)
  ]
}

resource "aws_secretsmanager_secret" "this" {
  for_each                = toset(local.secret_names)
  name                    = each.key
  recovery_window_in_days = 0 # 발표 후 즉시 삭제
}
