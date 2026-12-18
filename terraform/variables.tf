variable "team" {
  description = "조 이름(리소스 이름·태그 접두사)"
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
