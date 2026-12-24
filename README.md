# lms_infra

학습 사이트(LMS) AI 서비스의 AWS 인프라와 배포 설정 저장소.

- AWS 리소스: Terraform (`terraform/`)
- 쿠버네티스 배포: Helm 차트(`charts/`) + 환경별 값(`envs/`) + Argo CD(`argocd/`)
- 앱 코드는 별도 저장소에 있고, 앱 저장소의 release 워크플로가 `envs/values-aws.yaml`의 이미지 태그를 갱신한다.

## 목차

- 구조: [전체 구성도](#전체-구성도) · [네트워크](#네트워크) · [요청 흐름](#요청-흐름) · [배포와 모니터링](#배포와-모니터링) · [권한과 비밀값](#권한과-비밀값) · [환경 분리](#환경-분리)
- 검증: [가용성과 단일 장애점](#가용성과-단일-장애점) · [장애 테스트](#장애-테스트) · [콘솔 캡처](#콘솔-캡처)
- 운영: [작업 규칙](#작업-규칙) · [Terraform 시작하기](#terraform-시작하기) · [팀원 DB 접속](#팀원-db-접속) · [로그와 알림](#로그와-알림) · [하루 운영 비용](#하루-운영-비용) · [삭제 순서](#삭제-순서)

## 전체 구성도

[![전체 구성도](docs/images/architecture.svg)](docs/images/architecture.svg)

그림을 누르면 크게 볼 수 있다.

| 번호 | 흐름 |
| --- | --- |
| 1, 2 | 브라우저가 Route 53에서 주소를 찾고 HTTPS로 ALB에 접속한다. 인터넷에 열린 입구는 ALB 하나다 |
| 3, 4 | ALB가 경로로 나눈다. `/api`는 api, `/grafana`는 Grafana, 나머지는 web |
| 5 | review-worker가 이의신청을 처리할 때 mcp에서 학습 이력을 읽고 성적을 정정한다 |
| 6, 7 | api, mcp, 워커, Lambda, Grafana가 RDS를 쓰고, RDS는 2c의 대기 인스턴스에 동기 복제한다 |
| 8 | 외부 호출은 NAT 하나로 나간다. Bedrock(답변, 채점, 판정), OpenAI(질문 임베딩), AWS 공식 문서 검색(api 안에서 실행하는 AWS 문서 MCP) |
| 9~12 | 관리자가 올린 자료가 S3 → SQS → Lambda를 거쳐 조각과 임베딩으로 RDS에 저장된다. 3번 실패하면 DLQ로 간다. S3는 게이트웨이 엔드포인트로 접속한다 |
| 13~15 | main에 머지하면 Actions가 이미지를 ECR에 올리고 values의 태그를 바꾼다. Argo CD가 이를 보고 배포하고, 노드가 이미지를 받는다 |
| 16 | External Secrets가 Secrets Manager의 값을 쿠버네티스 Secret으로 만든다 |
| 17, 18 | api의 트레이스는 Tempo에, 지표는 Prometheus에 모이고 Grafana에서 본다 |
| 19, 20 | 앱 알람: Prometheus → Alertmanager → n8n → Slack |
| 21 | 앱 로그: Fluent Bit → CloudWatch Logs(7일), S3(30일) |
| 22, 23 | AWS 알람(ALB 5xx, RDS CPU)은 SNS를 거쳐, 예산 알림은 바로 이메일로 간다 |
| 24 | 팀원은 SSM 터널로만 DB에 접속한다 |
| 25 | api와 review-worker의 채팅 모델 호출은 LiteLLM 프록시로 모인다. 프록시가 Bedrock을 부르고, 토큰과 비용은 백엔드가 RDS에 기록한다. 임베딩은 거치지 않는다 |

모의시험 자리 확인은 응시자 브라우저에서 추론한다. 영상은 서버로 오지 않고 상태만 온다.

## 네트워크

```mermaid
flowchart TB
  NET((인터넷)) --> IGW[인터넷 게이트웨이]
  subgraph VPC["VPC 10.0.0.0/16"]
    IGW --> ALB
    subgraph PUB["퍼블릭 서브넷 · 2a 10.0.0.0/24 · 2c 10.0.1.0/24"]
      ALB["ALB (2a, 2c)"]
      NAT["NAT Gateway (2a)"]
    end
    subgraph APP["앱 서브넷 · 2a 10.0.16.0/20 · 2c 10.0.32.0/20"]
      N1["워커 2a"]
      N2["워커 2c"]
      L["Lambda"]
    end
    subgraph DATA["데이터 서브넷 · 2a 10.0.64.0/24 · 2c 10.0.65.0/24"]
      R1[("RDS 주 :5432")] -. 동기 복제 .-> R2[("RDS 대기")]
    end
    ALB -->|3000~8080| N1 & N2
    APP --> R1
    APP -->|외부 호출| NAT
  end
  NAT --> IGW
  APP -->|게이트웨이 엔드포인트| S3[("S3")]
```

| 라우트 테이블 | 서브넷 | 경로 |
| --- | --- | --- |
| public | 퍼블릭 2개 | 0.0.0.0/0 → 인터넷 게이트웨이 |
| private | 앱 2개 | 0.0.0.0/0 → NAT(2a), S3 → 게이트웨이 엔드포인트 |
| db | 데이터 2개 | VPC 내부만(인터넷 경로 없음) |

| 보안그룹 | 들어올 수 있는 곳 |
| --- | --- |
| ALB | 인터넷에서 80, 443(80은 443으로 리다이렉트) |
| 워커 노드 | ALB에서 3000~8080, 노드끼리 1025~65535와 DNS, EKS 컨트롤 플레인에서 관리 포트 |
| RDS | 워커 노드와 Lambda에서 5432 |
| Lambda | 없음 |

노드와 RDS에는 퍼블릭 IP가 없다. EKS API의 퍼블릭 접근은 허용한 IP로 제한한다.

## 요청 흐름

```mermaid
sequenceDiagram
  actor U as 수강생
  participant A as ALB
  participant P as api
  participant D as RDS
  participant G as LiteLLM
  participant X as Bedrock · OpenAI · AWS 문서
  participant W as review-worker
  participant M as mcp
  actor T as 강사
  U->>A: HTTPS 질문
  A->>P: /api
  P->>P: 입력 검사(하네스)
  P->>X: 질문 임베딩(OpenAI)
  P->>D: 완료한 단원의 자료 검색(pgvector)
  P->>X: 필요하면 AWS 문서 검색
  P->>G: 답변 생성
  G->>X: Bedrock 호출
  P->>P: 출력 검사(하네스)
  P->>D: 대화, 토큰, 비용 저장
  P-->>U: 답변과 근거
  U->>P: 이의신청
  P->>D: 작업 등록
  W->>D: 작업 가져오기
  W->>M: 학습 이력 조회
  W->>G: 재평가
  G->>X: Bedrock 호출
  W->>D: 체크포인트 저장 후 강사 결정 대기
  T->>P: 승인 또는 거절
  P->>D: 결정 저장
  W->>D: 같은 thread_id로 재개
  W->>M: 승인이면 성적 정정 1회
```

대기 상태를 메모리가 아니라 RDS에 저장하므로, 결정을 기다리는 동안 파드가 바뀌어도 이어서 처리한다.

## 배포와 모니터링

```mermaid
flowchart TB
  subgraph CD["배포"]
    DEV[개발자] -->|PR 머지| GH["GitHub Actions<br/>(OIDC)"]
    GH -->|커밋 해시 태그| ECR[(ECR)]
    GH -->|이미지 갱신| LMB[Lambda]
    GH -->|태그 커밋| GIT["lms_infra<br/>values-aws.yaml"]
    GIT -->|3분마다 확인| ARGO[Argo CD]
    ARGO -->|migrate → 앱 → seed| APP
    ECR -->|이미지| APP
  end
  APP["lms 앱"]
  subgraph OBS["모니터링"]
    APP -->|지표| PROM[Prometheus] --> GRA[Grafana]
    APP -->|트레이스| OTEL[OTel Collector] --> TEMPO[Tempo] --> GRA
    APP -->|로그| FB[Fluent Bit] --> CW["CloudWatch Logs"] & S3[(S3)]
    CWM["CloudWatch 지표"] --> GRA
    PROM --> AM[Alertmanager] --> N8N[n8n] --> SLACK[Slack]
    CWM -->|ALB 5xx, RDS CPU| SNS[SNS] --> MAIL[이메일]
  end
```

- 배포 기준은 Git 하나다. 클러스터를 직접 바꾸면 Argo CD가 되돌린다. 롤백은 태그 커밋을 `git revert`한다
- 이미지 태그는 커밋 해시만 쓰고, ECR에서 같은 태그를 덮어쓸 수 없다. 최근 20개만 보관한다

| 데이터 | 저장 위치 | 보관 | 저장소가 사라지면 |
| --- | --- | --- | --- |
| 지표 | Prometheus(EBS) | 3일 | 유실 허용 |
| 트레이스 | Tempo(EBS) | 3일 | 유실 허용 |
| 앱 로그 | CloudWatch Logs / S3 | 7일 / 30일 | 두 곳에 있음 |
| 학습 이력, 대화, 감사 로그, LLM 사용량 | RDS | 프로젝트 기간 | Multi-AZ, 자동 백업 1일 |
| 실패한 임베딩 작업 | SQS DLQ | 14일 | - |

## 권한과 비밀값

AWS 키를 파드나 저장소에 두지 않는다. 파드는 서비스 계정별 IRSA 역할, GitHub Actions는 저장소별 OIDC 역할(main 브랜치만)을 쓴다.

| 주체 | 할 수 있는 것 |
| --- | --- |
| LiteLLM | Bedrock 모델 호출 |
| api | 콘텐츠 버킷 읽기·쓰기, 임베딩 대기열에 작업 넣기, Bedrock 모델 호출(프록시를 끄고 직접 호출로 되돌릴 때 사용) |
| External Secrets | `lms/*` 비밀값 읽기 |
| Fluent Bit | `/lms/*` 로그 쓰기, 로그 버킷에 저장 |
| Grafana | CloudWatch 읽기 |
| ALB Controller, EBS CSI | AWS가 제공하는 정책 |
| Lambda | 원본 읽기, 대기열 처리, DB·OpenAI 비밀값 읽기 |
| GitHub Actions | 자기 ECR 저장소에 push, 백엔드만 Lambda 이미지 갱신 추가 |

비밀값은 Secrets Manager에만 있고 External Secrets가 1시간마다 쿠버네티스 Secret으로 옮긴다. DB 계정은 앱, 마이그레이션, Grafana(읽기 전용), 팀원별로 나눴다.

## 환경 분리

같은 이미지와 차트를 쓰고 values 파일만 바꾼다. 주소와 키는 모두 환경 변수로 받는다.

| 항목 | AWS(`values-aws.yaml`) | 로컬(`values-local.yaml`) |
| --- | --- | --- |
| 실행 환경 | EKS, 2 AZ | Multipass VM 1대(4 vCPU, 8GiB, 40GiB)의 k3s |
| web, api | 각 2개, AZ 분산, PDB | 각 1개, 분산과 PDB 끔 |
| 채팅 모델 호출 | LiteLLM 프록시 경유 | 라이브러리로 직접 호출 |
| DB | RDS | k3s 안의 PostgreSQL + pgvector |
| 콘텐츠 저장소 | S3 | MinIO |
| 임베딩 처리 | S3 → SQS → Lambda | content-worker(같은 처리 코드) |
| 비밀값 | Secrets Manager → External Secrets | `.env` → 쿠버네티스 Secret |
| 입구 | ALB, 도메인, ACM | localhost(브라우저 카메라는 localhost에서 HTTPS 없이 동작) |

로컬은 **설계까지만** 했다. `values-local.yaml`에는 api 개수와 Ingress 차이만 있고, 로컬용 PostgreSQL과 MinIO는 차트에 없다.

## 가용성과 단일 장애점

| 구성 요소 | 구성 | 1개가 멈추면 |
| --- | --- | --- |
| web, api | 각 2개, AZ마다 1개, PDB | 남은 AZ의 파드가 응답 |
| LiteLLM | 2개, AZ마다 1개, PDB | 남은 1개가 모델 호출을 처리. 둘 다 멈추면 튜터와 재평가가 실패하고, 주소를 비우면 직접 호출로 돌아간다 |
| 워커 노드 | 2대, AZ마다 1대 | 남은 노드가 응답, Auto Scaling이 새 노드 생성 |
| RDS | Multi-AZ | 대기 인스턴스로 자동 전환, 보통 1~2분 중단 |
| ALB | 2 AZ | AWS가 처리 |
| **mcp, review-worker** | 각 1개 | 이의신청과 신고 처리가 잠시 밀림. 작업은 RDS에 남아 다시 뜨면 이어서 처리 |
| **vision-worker** | 1개 | 시험 자리 상태 갱신이 잠시 멈춤 |
| **NAT Gateway** | 1개(2a) | 아래 참고 |
| 모니터링, n8n, Argo CD | 각 1개 | 관측, 알람, 배포만 멈춤. 서비스는 유지 |

NAT를 AZ마다 두지 않은 것은 비용 때문이다(1개에 하루 약 $1.5). NAT나 2a 전체가 멈추면 다음과 같다.

| 멈추는 것 | 계속되는 것 |
| --- | --- |
| 튜터 답변, 채점, 임베딩(Bedrock, OpenAI) | 로그인, 학습, 시험, 관리자 화면(ALB와 RDS만 사용) |
| 새 파드와 새 노드의 이미지 받기(ECR) | 이미 떠 있는 파드 |
| 비밀값 갱신, 로그 전송, Slack 알림 | 이미 만들어진 Secret, S3 접근 |

## 장애 테스트

절차는 [docs/failure-test.md](docs/failure-test.md), 결과와 캡처는 [docs/failure-test-results.md](docs/failure-test-results.md)에 있다. 상태 확인 주소는 외부에 열지 않으므로, 로그인 후 과목 목록 조회(DB 포함)를 1초마다 호출해 사용자가 겪는 중단 시간을 잰다.

## 콘솔 캡처

찍을 화면과 파일 이름은 [docs/captures.md](docs/captures.md)에 있다.

## 디렉터리

```
lms_infra/
├── terraform/          # AWS 리소스 (VPC, EKS, RDS, S3, SQS, Lambda, ECR, IAM, ACM, 알람)
├── litellm/            # LiteLLM 프록시 이미지 (Dockerfile, 모델 목록)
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

명령과 확인 방법은 [docs/teardown.md](docs/teardown.md)에 있다.

1. `enable_alb_record = false`로 apply (Alias 레코드 제거. ALB가 없으면 plan이 실패한다)
2. Argo CD Application 3개(lms, monitoring, platform) 삭제 (지운 것을 되살리지 않게)
3. Ingress 삭제 (ALB 제거)
4. 네임스페이스 lms, monitoring 삭제 (PVC와 EBS 볼륨 제거)
5. `terraform destroy`
6. 수동 RDS 스냅샷 삭제, 남은 리소스 확인
7. state 버킷 삭제
8. 외부 키 폐기, 가비아에서 sjinfra.kr 자동 갱신 끄기
