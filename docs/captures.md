# 콘솔 캡처 목록(INFRA-15)

`docs/images/`에 아래 이름으로 저장한다. 장애 테스트 캡처는 `failure-test-results.md`에 따로 있다. **12/24 삭제 전에 모두 찍는다.** 삭제하면 다시 찍을 수 없다.

공개 저장소이므로 콘솔 오른쪽 위의 사용자 이름, 이메일, 내 IP, 비밀값을 가린다. 계정 ID와 ARN은 그대로 둬도 된다.

| 완료 | 파일 이름 | 화면 | 보여야 하는 것 |
| --- | --- | --- | --- |
| [ ] | `vpc-map.png` | VPC → lms-1jo → 리소스 맵 | 서브넷 6개, 라우트 테이블, NAT 1개 |
| [ ] | `route-private.png` | 라우트 테이블 `lms-1jo-private` → 라우팅 | NAT와 S3 엔드포인트(pl-) 경로 |
| [ ] | `route-db.png` | 라우트 테이블 `lms-1jo-db` → 라우팅 | local 하나만 |
| [ ] | `sg-rds.png` | 보안 그룹 `lms-1jo-rds` → 인바운드 | 5432, 출발지가 보안 그룹 2개 |
| [ ] | `nodes-az.png` | EC2 → 인스턴스 | 2대, 2a와 2c, 퍼블릭 IP 없음 |
| [ ] | `pods-az.png` | 터미널: `kubectl get pods -n lms -o wide` | web, api, litellm이 각각 서로 다른 노드 |
| [ ] | `rds-multiaz.png` | RDS → lms-1jo → 구성 | 다중 AZ 예, 보조 영역 2c |
| [ ] | `alb-az.png` | 로드 밸런서 → 네트워크 매핑 | 2a, 2c |
| [ ] | `alb-rules.png` | 로드 밸런서 → 443 리스너 규칙 | /api, /grafana, 그 외 |
| [ ] | `target-api.png` | 대상 그룹 `k8s-lms-api-…` → 대상 | 2개 모두 정상 |
| [ ] | `https.png` | 브라우저: sjinfra.kr | 자물쇠와 인증서 |
| [ ] | `argocd.png` | Argo CD 앱 목록 | 5개 모두 Synced, Healthy |
| [ ] | `argocd-lms.png` | Argo CD → lms | 리소스 트리 |
| [ ] | `actions-release.png` | GitHub → lms_backend → Actions → release | 성공한 실행 |
| [ ] | `ecr.png` | ECR → lms/api | 커밋 해시 태그 |
| [ ] | `secrets.png` | Secrets Manager 목록 | 이름만(값은 열지 않는다) |
| [ ] | `s3-sqs-lambda.png` | Lambda → lms-1jo-embedder → 함수 개요 | SQS 트리거 |
| [ ] | `grafana-services.png` | Grafana → LMS 서비스 상태 | AZ별 파드 수 |
| [ ] | `grafana-errors.png` | Grafana → LMS 오류 진단 | 오류율, 실패한 요청 |
| [ ] | `grafana-trace.png` | Grafana → 튜터 요청의 트레이스 | 처리 단계 |
| [ ] | `cloudwatch.png` | CloudWatch → 대시보드 lms-1jo | ALB, RDS, 임베딩 대기열 |
| [ ] | `alarm-slack.png` | Slack | 발생, 해결 메시지 |
| [ ] | `alarm-email.png` | 이메일 | CloudWatch 알람 |
| [ ] | `cost.png` | Cost Explorer, 일별 · 서비스별 | 12/22 이후 비용 |
