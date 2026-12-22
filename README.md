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

state 버킷(`lms-1jo-tfstate`)은 콘솔에서 한 번만 만든다. 버전 관리를 켜고 퍼블릭 접근을 막는다.

## 첫 적용

[docs/day1-runbook.md](docs/day1-runbook.md)를 따른다.

## 삭제 순서

1. Argo CD Application과 Ingress 삭제 (ALB 제거)
2. PVC 삭제 (EBS 볼륨 제거)
3. `terraform destroy`
4. state 버킷 삭제
5. 가비아에서 sjinfra.kr 자동 갱신 끄기
# AWS 공식 문서 MCP 설정 (A-2)

`charts/lms/files/aws-docs-scope.json`에 SAA-C03 11개 단원의 공식 문서 매핑을 관리한다.
API를 켜면 차트가 `<릴리스 이름>-aws-docs-scope` ConfigMap을 만들고
API 컨테이너의 `/etc/lms/aws-docs-scope.json`에 읽기 전용으로 제공한다.
`LMS_AWS_DOCS_SCOPE_FILE`도 이 경로로 설정한다.
JSON 변경 시 checksum이 바뀌어 API가 롤링 재시작된다.
`awsDocs.enabled=false`로 이 마운트를 끌 수 있다.

이 설정은 백엔드 A-2의 JSON 파일 로딩 기능이 포함된 이미지부터 사용한다.
API 이미지 릴리스 후 `envs/values-aws.yaml`의 태그와 `api.enabled`를 확인하고,
Helm 변경을 main에 병합하면 Argo CD의 lms Application이 동기화한다.
인프라 저장소의 JSON이 배포 시 사용하는 매핑이므로 단원별 변경도 이 파일에 반영한다.
