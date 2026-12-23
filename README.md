# lms_infra

학습 사이트(LMS) AI 서비스의 AWS 인프라와 배포 설정 저장소.

- AWS 리소스: Terraform (`terraform/`)
- 쿠버네티스 배포: Helm 차트(`charts/`) + 환경별 값(`envs/`) + Argo CD(`argocd/`)
- 앱 코드는 별도 저장소에 있고, 앱 저장소의 release 워크플로가 `envs/values-aws.yaml`의 이미지 태그를 갱신한다.

## 디렉터리

```
lms_infra/
├── terraform/          # AWS 리소스 (VPC, EKS, RDS, S3, SQS, Lambda, ECR, IAM, ACM, 알람)
├── charts/
│   ├── lms/            # web·api·MCP·LiteLLM 앱 차트
│   └── monitoring/     # Prometheus·Tempo·OTel·Fluent Bit 값, Grafana 대시보드
├── envs/
│   ├── values-aws.yaml
│   └── values-local.yaml
├── argocd/             # Application 정의 (애드온, 앱, 모니터링)
├── scripts/            # DB 초기화 SQL, 장애 테스트 측정 스크립트
└── .github/workflows/  # terraform fmt·validate, helm lint
```

## 작업 규칙

- main 변경은 PR로 합친다. 작업 번호로 브랜치를 만든다(`feat/T-I02-vpc`). 앱 저장소 release 워크플로의 이미지 태그 커밋(`envs/values-aws.yaml`의 `<서비스>.image.tag`)만 예외로 main에 바로 push된다.
- Terraform 변경 PR에는 `terraform plan` 결과를 붙인다. apply는 리뷰 후 인프라 담당이 실행한다.
- 비밀값은 저장소에 넣지 않는다. AWS는 Secrets Manager, 로컬은 `.env`(Git 제외)를 쓴다.

## Terraform 시작하기

```bash
cd terraform
cp backend.hcl.example backend.hcl        # state 버킷 이름 입력
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan
```

도메인 `sjinfra.kr`은 가비아에 등록돼 있고, Route 53 호스팅 영역은 Terraform(`terraform/dns.tf`)이 만든다. 영역을 만든 뒤 가비아 네임서버를 Route 53 값으로 바꾼다.

ALB는 Ingress가 만들고(ALB Controller), `sjinfra.kr` A(Alias) 레코드는 `enable_alb_record = true`일 때 Terraform이 관리한다. Ingress가 생긴 뒤 true로 바꿔 apply한다. ALB가 다시 생기면(Ingress 재생성 등) apply를 한 번 더 실행한다.

state 버킷(`lms-1jo-tfstate`)은 콘솔에서 한 번만 만든다. 버전 관리를 켜고 퍼블릭 접근을 막는다.

## 첫 적용

[docs/day1-runbook.md](docs/day1-runbook.md)를 따른다.

## 팀원 DB 접속

[docs/db-access.md](docs/db-access.md)를 따른다.

## 로그와 알림

앱 로그는 Fluent Bit가 CloudWatch Logs(`/lms/app`, 7일)와 S3(`lms-1jo-logs-archive`의 `app/연/월/일/`)로 보낸다. 요청 하나는 CloudWatch Logs Insights에서 `request_id`로 찾는다.

```
fields @timestamp, service, message, status_code
| filter request_id = "req_..."
```

알림은 두 갈래다. `notify: slack` 라벨이 붙은 Prometheus 알람은 Alertmanager → n8n → Slack으로, CloudWatch 알람은 SNS → 이메일로 간다. n8n 워크플로의 원본은 `charts/monitoring/workflows/`이며 화면에서 고친 내용은 파드가 다시 뜨면 사라진다.

## 하루 운영 비용

| 구분 | 하루 | 기준 |
| --- | --- | --- |
| AWS | $14.15 | 현재 구성을 24시간 운영 |
| LLM | $1.42 | 12/22 실제 호출(튜터 질문 82건) |
| **합계** | **$15.58** | 부가세, 크레딧 제외 |

항목별 계산과 단가 출처는 [docs/cost.md](docs/cost.md)에 있다.

## 삭제 순서

1. `enable_alb_record = false`로 apply (Alias 레코드 제거. ALB가 없으면 plan이 실패한다)
2. Argo CD Application과 Ingress 삭제 (ALB 제거)
3. PVC 삭제 (EBS 볼륨 제거)
4. `terraform destroy`
5. state 버킷 삭제
6. 가비아에서 sjinfra.kr 자동 갱신 끄기
