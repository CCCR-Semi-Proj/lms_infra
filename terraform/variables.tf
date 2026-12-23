# ---- 공통 ----
variable "team" {
  description = "조 이름. 리소스 이름·태그 접두사(lms-<team>)"
  type        = string
}

variable "owner" {
  description = "리소스 담당자(비용 태그)"
  type        = string
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "github_org" {
  type    = string
  default = "CCCR-Semi-Proj"
}

# ---- 네트워크 ----
variable "azs" {
  type    = list(string)
  default = ["ap-northeast-2a", "ap-northeast-2c"]
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "public_subnets" {
  type    = list(string)
  default = ["10.0.0.0/24", "10.0.1.0/24"]
}

variable "app_subnets" {
  type    = list(string)
  default = ["10.0.16.0/20", "10.0.32.0/20"]
}

variable "data_subnets" {
  type    = list(string)
  default = ["10.0.64.0/24", "10.0.65.0/24"]
}

# ---- 도메인·비용 ----
variable "domain_name" {
  description = "가비아에 등록한 도메인(sjinfra.kr). 호스팅 영역은 Terraform이 만든다"
  type        = string
}

variable "budget_amount_usd" {
  description = "월 예산(USD)"
  type        = number
}

variable "budget_emails" {
  description = "예산 알림을 받을 이메일"
  type        = list(string)

  validation {
    condition     = alltrue([for e in var.budget_emails : can(regex("^[^<>@[:space:]]+@[^<>@[:space:]]+$", e))])
    error_message = "이메일 주소만 적는다. 꺾쇠(< >)나 공백은 넣지 않는다."
  }
}

# ---- EKS ----
variable "eks_version" {
  description = "EKS 표준 지원 버전 중 최신(예: 1.33). 콘솔에서 확인 후 기입"
  type        = string
}

variable "admin_cidrs" {
  description = "EKS API 퍼블릭 엔드포인트에 접근할 조원 IP(/32)"
  type        = list(string)
}

variable "node_instance_type" {
  type    = string
  default = "t3.large"
}

# ---- RDS ----
variable "postgres_version" {
  description = "pgvector를 지원하는 RDS PostgreSQL 버전(예: 16.x). 콘솔에서 확인 후 기입"
  type        = string
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.small"
}

variable "rds_multi_az" {
  description = "2a 기본 + 2c 대기(INFRA-12). false면 2a 한 곳만 쓴다"
  type        = bool
  default     = true
}

# ---- Bedrock ----
variable "bedrock_resource_arns" {
  description = "api·LiteLLM이 호출할 Bedrock 리소스. 모델 확정 후 해당 ARN만 남긴다"
  type        = list(string)
  default = [
    "arn:aws:bedrock:*::foundation-model/*",
    "arn:aws:bedrock:*:*:inference-profile/*",
  ]
}

variable "enable_alb_record" {
  description = "sjinfra.kr → ALB Alias 레코드. ALB는 Ingress(ALB Controller)가 만들므로 Ingress가 생긴 뒤 true로 바꾼다"
  type        = bool
  default     = false
}

# ---- 팀원 DB 접속 ----
variable "db_editors" {
  description = "DB 편집 권한을 줄 팀원의 짧은 영문 이름. IAM 사용자 lms-1jo-db-<이름>을 만든다. 공개 저장소이므로 tfvars에만 적는다"
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for n in var.db_editors : can(regex("^[a-z][a-z0-9_]{1,20}$", n))])
    error_message = "이름은 영문 소문자로 시작하고 소문자, 숫자, _만 쓴다(2~21자)."
  }
}
