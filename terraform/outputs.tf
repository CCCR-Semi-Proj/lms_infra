output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnets
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "irsa_role_arns" {
  value = { for k, r in aws_iam_role.irsa : k => r.arn }
}

output "github_role_arns" {
  value = { for k, r in aws_iam_role.github : k => r.arn }
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "rds_endpoint" {
  value = aws_db_instance.main.address
}

output "rds_master_secret_arn" {
  value = aws_db_instance.main.master_user_secret[0].secret_arn
}

output "route53_name_servers" {
  description = "가비아 네임서버에 넣을 값"
  value       = aws_route53_zone.main.name_servers
}

output "site_url" {
  description = "enable_alb_record가 true일 때만 값이 있다"
  value       = var.enable_alb_record ? "https://${var.domain_name}" : null
}

output "acm_certificate_arn" {
  value = aws_acm_certificate_validation.main.certificate_arn
}

output "sqs_queue_url" {
  value = aws_sqs_queue.embed.url
}

output "s3_buckets" {
  value = { for k, b in aws_s3_bucket.this : k => b.bucket }
}

output "lambda_security_group_id" {
  value = aws_security_group.lambda.id
}
