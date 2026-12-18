# 첫 적용 순서 (T-I00~T-I05)

## 적용 전에 끝내 둘 것

- [ ] 도메인 sjinfra.kr 가비아 등록 확인(호스팅 영역은 Terraform이 만든다)
- [ ] state 버킷 생성, `Project` 태그 부착, `backend.hcl` 작성, `terraform init` 성공
- [ ] Service Quotas: EC2 On-Demand Standard vCPU 6 이상, Elastic IP 여유 1개 이상
- [ ] Bedrock 콘솔에서 생성·임베딩 모델 호출 확인(서울 리전)
- [ ] `terraform.tfvars` 작성: team, owner, domain_name, budget, eks_version, admin_cidrs, postgres_version
- [ ] `policies/aws-load-balancer-controller.json` 받기(policies/README.md)
- [ ] `terraform validate`, `terraform plan` 통과, plan을 PR에 첨부
- [ ] argocd/addons의 `<차트 버전>` 채우기(`helm search repo`)

## 적용 당일

1. `terraform apply -target=aws_route53_zone.main` → `terraform output route53_name_servers` 4개를 가비아 네임서버로 바꾸고, `nslookup -type=NS sjinfra.kr 8.8.8.8`로 위임 확인
1. `terraform apply` (EKS·RDS 생성에 15~20분, NS 위임이 안 되면 ACM 검증에서 멈춘다)
2. 기다리는 동안 `charts/lms` 작업
3. `aws eks update-kubeconfig --region ap-northeast-2 --name $(terraform -chdir=terraform output -raw cluster_name)`
4. `kubectl get nodes -L topology.kubernetes.io/zone` → 2a·2c 확인
5. Argo CD 설치: `helm install argocd argo/argo-cd -n argocd --create-namespace`
6. argocd/addons의 `<cluster_name>`, `<vpc_id>`, `<irsa_role_arns...>`를 `terraform output` 값으로 채워 커밋
7. `kubectl apply -f argocd/addons/` → ALB Controller, External Secrets, platform Synced 확인
8. 비밀번호 생성(`openssl rand -base64 24`) → Secrets Manager에 넣기 → `scripts/db-init.sql` 실행
9. Billing 콘솔에서 `Project` 비용 할당 태그 활성화
10. 다른 담당에게 전달
    - 백엔드: `rds_endpoint`, 비밀값 이름, `s3_buckets`, `sqs_queue_url`
    - 프론트·백엔드: `ecr_repository_urls`, `github_role_arns`

## 이번 적용에 들어가지 않는 것

- Lambda 함수(lambda.tf): embedder 이미지가 ECR에 있어야 만들 수 있다 → T-I09
- CloudWatch 로그 그룹·대시보드·알람(monitoring.tf) → T-I11
- 도메인 A(Alias) 레코드: ALB가 생긴 뒤 → T-I08
