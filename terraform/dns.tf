# T-I01 도메인·인증서. 도메인은 가비아에 등록돼 있고, 호스팅 영역은 여기서 만든다.
# 영역 생성 후 name_servers(output route53_name_servers)를 가비아 네임서버로 바꿔야 ACM 검증이 끝난다.
resource "aws_route53_zone" "main" {
  name          = var.domain_name
  force_destroy = true # 발표 후 삭제용
}

resource "aws_acm_certificate" "main" {
  domain_name       = var.domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.main.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  zone_id         = aws_route53_zone.main.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
}

resource "aws_acm_certificate_validation" "main" {
  certificate_arn         = aws_acm_certificate.main.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

# ALB를 가리키는 A(Alias) 레코드는 ALB가 생긴 뒤(T-I08)에 추가한다.
