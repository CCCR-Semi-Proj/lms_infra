# 리소스 삭제 순서(INFRA-16)

발표가 끝난 뒤 위에서부터 차례로 실행한다. **1단계부터 사이트가 열리지 않고, 되돌릴 수 없다.** 명령은 PowerShell 기준이고 저장소 폴더에서 실행한다.

2026-12-24에 확인한 삭제 대상: Terraform 리소스 147개, ALB 1개, EBS 볼륨(PVC) 2개, 수동 RDS 스냅샷 2개, state 버킷 1개.

**지우지 않는 것:** IAM 사용자 `admin`, `foglio-hyeji`(이 프로젝트의 Terraform이 만들지 않았다), 기본 VPC.

## 0. 시작 전

- [ ] 발표와 질의응답이 모두 끝났다
- [ ] 팀원에게 알리고, 세 저장소의 머지를 멈췄다
- [ ] 남길 자료를 받아 뒀다. DB 데이터, S3의 강의 원본, Grafana 그래프, 로그는 삭제하면 되살릴 수 없다

계정과 클러스터가 맞는지 확인한다. 계정은 `871528008257`, 클러스터 이름에는 `lms-1jo`가 나와야 한다.

```powershell
aws sts get-caller-identity --query Account --output text
```

```powershell
kubectl config current-context
```

강의 원본이 필요하면 저장소 밖에 받는다(약 8 MB).

```powershell
aws s3 sync s3://lms-1jo-content-raw "$HOME\lms-backup\content-raw"
```

## 1. 도메인 연결 끊기

`terraform/terraform.tfvars`에서 `enable_alb_record = false`로 바꾸고 apply한다. ALB를 먼저 지우면 Terraform이 ALB를 찾지 못해 plan이 실패하므로 이 단계가 먼저다.

```powershell
terraform -chdir=terraform apply
```

예상: `0 to add, 1 to change, 2 to destroy`(도메인 레코드와 ALB 알람 삭제, 대시보드 변경). 다르면 `no`를 입력하고 멈춘다.

## 2. Argo CD가 되살리지 못하게 하기

Argo CD는 지운 것을 다시 만든다. 앱 등록만 먼저 지운다. `aws-load-balancer-controller`는 3단계에서 ALB를 지워야 하므로 **남긴다**.

```powershell
kubectl delete application -n argocd lms monitoring platform
```

## 3. ALB 삭제

```powershell
kubectl delete ingress -n lms lms
```

```powershell
kubectl delete ingress -n monitoring monitoring-grafana
```

1~3분 뒤 확인한다. **아무것도 나오지 않아야** 다음으로 간다.

```powershell
aws elbv2 describe-load-balancers --region ap-northeast-2 --query "LoadBalancers[].LoadBalancerName" --output text
```

## 4. 앱과 EBS 볼륨 삭제

네임스페이스를 지우면 파드가 먼저 내려가고 PVC와 EBS 볼륨이 이어서 지워진다.

```powershell
kubectl delete namespace lms monitoring
```

볼륨 확인. **아무것도 나오지 않아야** 한다.

```powershell
kubectl get pv
```

## 5. Terraform 리소스 삭제

```powershell
terraform -chdir=terraform destroy
```

예상: `0 to add, 0 to change`이고 삭제 수는 약 145개다(1단계에서 2개가 이미 지워짐). EKS, RDS, Lambda 네트워크 때문에 수십 분 걸릴 수 있다. 창을 닫거나 PC를 재우지 않는다.

중간에 실패하면 같은 명령을 다시 실행한다. 이미 지운 것은 건너뛴다.

| 멈추는 곳 | 원인 | 할 일 |
| --- | --- | --- |
| 보안 그룹 `lms-1jo-lambda`, 서브넷 | Lambda 네트워크 인터페이스가 늦게 지워짐 | 20~40분 기다린 뒤 다시 destroy |
| 서브넷, VPC의 `DependencyViolation` | 남은 ALB, 보안 그룹, 네트워크 인터페이스 | 아래 명령으로 남은 것을 찾는다 |
| ACM 인증서 `ResourceInUse` | ALB가 남아 있음 | 3단계 다시 확인 |

```powershell
aws ec2 describe-network-interfaces --region ap-northeast-2 --filters Name=vpc-id,Values=vpc-0caa14bb177509fd9 --query "NetworkInterfaces[].[NetworkInterfaceId,Status,Description]" --output table
```

```powershell
aws ec2 describe-security-groups --region ap-northeast-2 --filters Name=vpc-id,Values=vpc-0caa14bb177509fd9 --query "SecurityGroups[].[GroupId,GroupName]" --output table
```

## 6. 수동 RDS 스냅샷 삭제

Terraform이 만들지 않아 destroy 뒤에도 남고 비용이 나온다.

```powershell
aws rds delete-db-snapshot --region ap-northeast-2 --db-snapshot-identifier lms-1jo-before-multiaz
```

```powershell
aws rds delete-db-snapshot --region ap-northeast-2 --db-snapshot-identifier lms-1jo-before-team-edit
```

## 7. 남은 것 확인

```powershell
terraform -chdir=terraform state list
```

아무것도 나오지 않아야 한다. 이어서 AWS를 직접 조회한다. 결과가 모두 비어 있어야 한다.

```powershell
aws ec2 describe-instances --region ap-northeast-2 --filters Name=instance-state-name,Values=running,stopped --query "Reservations[].Instances[].InstanceId" --output text
```

```powershell
aws ec2 describe-nat-gateways --region ap-northeast-2 --filter Name=state,Values=available --query "NatGateways[].NatGatewayId" --output text
```

```powershell
aws ec2 describe-addresses --region ap-northeast-2 --query "Addresses[].PublicIp" --output text
```

```powershell
aws ec2 describe-volumes --region ap-northeast-2 --query "Volumes[].[VolumeId,State]" --output text
```

```powershell
aws rds describe-db-instances --region ap-northeast-2 --query "DBInstances[].DBInstanceIdentifier" --output text
```

```powershell
aws rds describe-db-snapshots --region ap-northeast-2 --query "DBSnapshots[].DBSnapshotIdentifier" --output text
```

```powershell
aws eks list-clusters --region ap-northeast-2 --query clusters --output text
```

```powershell
aws logs describe-log-groups --region ap-northeast-2 --query "logGroups[?contains(logGroupName,'lms')].logGroupName" --output text
```

EKS 로그 그룹 `/aws/eks/lms-1jo/cluster`는 삭제 중에 다시 생길 수 있다. 보이면 지운다.

```powershell
aws logs delete-log-group --region ap-northeast-2 --log-group-name /aws/eks/lms-1jo/cluster
```

KMS 키가 `PendingDeletion`으로 남는 것은 정상이다. 대기 기간이 지나면 저절로 지워지고, 대기 중에는 비용이 없다.

## 8. state 버킷 삭제

**7단계가 모두 비어 있을 때만** 지운다. state가 없으면 남은 리소스를 Terraform으로 지울 수 없다. 버전 관리가 켜져 있어 콘솔에서 지운다.

1. S3 콘솔에서 `lms-1jo-tfstate`를 선택하고 **비어 있음**(버킷 비우기)을 실행한다
2. 같은 버킷을 **삭제**한다

## 9. AWS 밖 정리

- [ ] OpenAI API 키 폐기
- [ ] Slack 웹훅 삭제
- [ ] GitHub 배포용 토큰이나 앱이 있으면 폐기
- [ ] 가비아에서 sjinfra.kr 자동 갱신 끄기
- [ ] PC의 `terraform/terraform.tfvars`, `terraform/backend.hcl` 삭제

## 10. 비용 0 확인

Cost Explorer는 하루 정도 늦게 집계된다. **12/26에** 일별·서비스별로 열어 12/25 비용이 0에 가까운지 확인하고 캡처한다. 비용이 남아 있으면 서비스 이름으로 7단계에서 빠진 것을 찾는다.
