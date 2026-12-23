# CLAUDE.md — lms_infra

학습 사이트(LMS) AI 서비스의 AWS 인프라·배포 설정 저장소. 12/24 발표 후 전부 삭제하는 단기 프로젝트다.
계획 문서는 노션 「lms 프로젝트」(인프라 설계 / 인프라 작업 일정표 / 인프라 작업 명세서)에 있고, 이 파일은 그 요약이다. 충돌하면 노션이 기준이며, 이 파일과 다르게 구현해야 하면 먼저 사람에게 묻는다.

## 저장소 경계

| 저장소 | 내용 |
| --- | --- |
| lms_infra (여기) | Terraform, Helm 차트, 환경별 values, Argo CD Application, LiteLLM 이미지 |
| lms_frontend | web 코드. release가 ECR lms/web push 후 이 저장소의 `envs/values-aws.yaml` 태그 갱신 |
| lms_backend | api·MCP·embedder(Lambda) 코드. ECR lms/api·lms/mcp·lms/embedder |

앱 코드는 여기 두지 않는다.

## 핵심 결정 (바꾸지 말 것)

- 조 이름 1jo(리소스 접두사 lms-1jo), 도메인 sjinfra.kr: 가비아 등록 + Route 53 호스팅 영역(Terraform)
- 리전 ap-northeast-2, AZ 2a·2c. VPC 10.0.0.0/16, 서브넷 퍼블릭 /24 ×2, 앱 /20 ×2(10.0.16.0/20, 10.0.32.0/20), 데이터 /24 ×2(10.0.64.0/24, 10.0.65.0/24)
- NAT Gateway 1개(2a) + S3 게이트웨이 엔드포인트. 인터페이스 엔드포인트는 쓰지 않는다
- 인터넷에 열리는 건 HTTPS ALB 하나. ALB·대상 그룹은 ALB Controller가 만든다(Terraform 아님)
- EKS 관리형 노드 그룹 t3.large ×2(AZ당 1). api는 2개, zone topologySpread + PDB
- RDS PostgreSQL + pgvector, 개발 중 Single-AZ → 12/22 Multi-AZ
- 비밀값은 Secrets Manager → External Secrets → 쿠버네티스 Secret. AWS 권한은 IRSA만
- 비전 추론은 응시자 브라우저에서. 서버에는 상태만 온다
- 알람: Prometheus → Alertmanager → n8n(클러스터 내부) → Slack, CloudWatch → SNS → 이메일

## 도구 경계

- AWS 리소스는 `terraform/`에서만 만든다. 콘솔에서 바꾸면 코드에 반영한다
- 쿠버네티스 안쪽(애드온·앱·모니터링)은 Argo CD + Helm만. Terraform helm/kubernetes provider는 쓰지 않는다
- kubectl로 배포하지 않는다. 확인·디버깅·장애 테스트에만 쓴다
- Argo CD 자체만 최초 1회 수동 helm install

## 디렉터리

```
terraform/   versions.tf backend.tf providers.tf locals.tf variables.tf outputs.tf
             vpc.tf dns.tf ecr.tf github_oidc.tf budget.tf eks.tf irsa.tf rds.tf secrets.tf s3.tf sqs.tf
             (T-I09에 lambda.tf, T-I11에 monitoring.tf 추가) policies/
litellm/             LiteLLM 프록시 이미지(Dockerfile, config.yaml). main에 합쳐지면 litellm 워크플로가 ECR에 올린다
charts/lms/          web·api·mcp·litellm
charts/monitoring/   kube-prometheus-stack·tempo·otel-collector·fluent-bit 값, dashboards/
envs/                values-aws.yaml, values-local.yaml
argocd/addons/       애드온 Application (ALB Controller, External Secrets, platform)
argocd/platform/     PriorityClass, ClusterSecretStore, 네임스페이스
scripts/             db-init.sql, probe.sh
```

## 반드시 지킬 것

- 비밀값(비밀번호, 키, 토큰, 웹훅 URL)을 코드·tfvars·values·로그에 넣지 않는다. 이 저장소는 공개 저장소다
- AWS 계정 ID와 ARN(IRSA 역할, ACM, ECR 주소)은 비밀값이 아니므로 values·Application에 커밋해도 된다
- `terraform.tfvars`, `backend.hcl`, `.env`, `*.tfstate`는 커밋하지 않는다
- 이미지 태그는 Git 커밋 해시만. `latest` 금지
- terraform-aws-modules(vpc·eks·rds·iam) 사용, 모듈 버전 고정
- 리소스 이름 `lms-<역할>-<az>`, 모든 리소스에 default_tags(Project, Owner, Env)
- 삭제를 막는 설정을 켜지 않는다(deletion_protection false, S3·ECR force_destroy true, Secrets Manager 삭제 대기 0)
- RDS 마스터 비밀번호는 Secrets Manager 자동 관리(manage_master_user_password)
- 파드에는 resources, preStop, priorityClassName(api·web lms-high, 워커·운영 도구 lms-low)을 넣는다
- HTTP 서비스에는 readiness·liveness probe를 넣는다. 경로는 values로 받고, 백엔드는 /readyz·/healthz가 생기기 전까지 /health를 쓴다. 워커는 heartbeat가 생기기 전까지 probe 없이 둔다

## 공통 규격

- 네임스페이스: lms, monitoring, ops, argocd, external-secrets
- 서비스 주소: api.lms:8000, mcp.lms:8080, litellm.lms:4000, otel-collector.monitoring:4317
- 비밀값 이름: lms/db, lms/db-migrator, lms/db-litellm, lms/db-grafana, lms/openai, lms/litellm, lms/slack, lms/auth
- 추적 식별자(로그·트레이스·DB 공통): user_id, request_id, thread_id, trace_id, approval_id, exam_session_id
- Helm values에서 CI가 바꾸는 키는 `<서비스>.image.tag` 하나뿐
- S3 원본 키: `raw/{unit_id}/{doc_id}/v{version}/{파일명}`
- terraform output: vpc_id, private_subnet_ids, cluster_name, irsa_role_arns, rds_endpoint, ecr_repository_urls, acm_certificate_arn, sqs_queue_url

## 작업 흐름

1. 작업 번호(T-I00~T-I16)마다 브랜치 `feat/T-Ixx-<이름>`
2. 코드 → `terraform fmt -recursive` → `terraform validate` → `terraform plan`
3. PR 본문에 작업 번호와 plan 요약을 붙인다(.github/pull_request_template.md)
4. apply는 사람이 한다. Claude는 `terraform apply`·`destroy`를 실행하지 않는다
5. apply 후 `terraform plan`이 No changes인지 확인

## 자주 쓰는 명령

```bash
cd terraform && terraform init -backend-config=backend.hcl
terraform fmt -recursive && terraform validate && terraform plan
aws eks update-kubeconfig --region ap-northeast-2 --name <cluster_name>
kubectl get nodes -L topology.kubernetes.io/zone
kubectl get pods -n lms -o wide
helm lint charts/lms -f envs/values-aws.yaml
```

## 아직 정해지지 않은 값 (임의로 채우지 말 것)

월 예산 금액, Bedrock 생성 모델 ID, EKS API 퍼블릭 접근 허용 IP(조원 추가 시). 임베딩은 OpenAI text-embedding-3-large·1536차원으로 확정(백엔드 README 기준).
필요하면 `variables.tf`에 변수로 두고 기본값 없이 남긴다.

## AI 사용 기록

AI로 만든 변경은 PR 본문에 "AI에 요청한 것 / 사람이 고친 것"을 한두 줄 남긴다(협업 규칙).
