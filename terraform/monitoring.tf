# T-I11 앱 로그 그룹, CloudWatch 알람 → SNS → 이메일, 대시보드
# Slack 알람은 클러스터 안(Alertmanager → n8n)에서 따로 보낸다(charts/monitoring).

# Fluent Bit(IRSA fluent-bit)가 쓴다. 7일이 지난 로그는 S3 logs-archive에서 찾는다.
resource "aws_cloudwatch_log_group" "app" {
  name              = "/lms/app"
  retention_in_days = 7
}

resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
}

# 받는 사람이 메일의 구독 확인 링크를 눌러야 알람이 간다
resource "aws_sns_topic_subscription" "alerts_email" {
  for_each  = toset(var.budget_emails)
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${local.name}-rds-cpu"
  alarm_description   = "RDS CPU 평균이 10분 동안 80% 이상"
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = { DBInstanceIdentifier = aws_db_instance.main.identifier }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 80
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

# ALB는 Ingress가 만들므로 enable_alb_record = true일 때만 찾을 수 있다(dns.tf).
# 앱이 낸 5xx(Target)와 정상 파드가 없어 ALB가 낸 5xx(ELB)를 더한다. 5xx가 없으면 지표도 없어 정상으로 본다.
resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  count               = var.enable_alb_record ? 1 : 0
  alarm_name          = "${local.name}-alb-5xx"
  alarm_description   = "ALB 5xx 응답이 5분에 5건 이상"
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "total"
    expression  = "FILL(target, 0) + FILL(elb, 0)"
    label       = "5xx"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = { target = "HTTPCode_Target_5XX_Count", elb = "HTTPCode_ELB_5XX_Count" }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = metric_query.value
        dimensions  = { LoadBalancer = data.aws_lb.ingress[0].arn_suffix }
        stat        = "Sum"
        period      = 300
      }
    }
  }
}

locals {
  rds_dimension = ["DBInstanceIdentifier", aws_db_instance.main.identifier]

  dashboard_widgets = concat(
    flatten([for lb in data.aws_lb.ingress[*].arn_suffix : [
      { title = "ALB 요청 수", stat = "Sum", metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", lb]] },
      { title = "ALB 5xx", stat = "Sum", metrics = [
        ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", lb, { label = "앱 5xx" }],
        ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", lb, { label = "ALB 5xx" }],
      ] },
    ]]),
    [
      { title = "RDS CPU(%)", stat = "Average", metrics = [concat(["AWS/RDS", "CPUUtilization"], local.rds_dimension)] },
      { title = "RDS 연결 수", stat = "Maximum", metrics = [concat(["AWS/RDS", "DatabaseConnections"], local.rds_dimension)] },
      { title = "임베딩 대기열", stat = "Maximum", metrics = [
        ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.embed.name, { label = "대기" }],
        ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.embed_dlq.name, { label = "실패(DLQ)" }],
      ] },
    ],
  )
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = local.name
  dashboard_body = jsonencode({
    widgets = [for i, w in local.dashboard_widgets : {
      type   = "metric"
      x      = (i % 2) * 12
      y      = floor(i / 2) * 6
      width  = 12
      height = 6
      properties = merge(w, {
        period = 300
        region = var.region
        view   = "timeSeries"
        yAxis  = { left = { min = 0 } }
      })
    }]
  })
}
