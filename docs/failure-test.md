# 장애 테스트(INFRA-13)

운영 환경에서 하나씩 실행한다. 앞 테스트가 완전히 복구된 뒤 다음으로 넘어간다. 노드 중지는 영향이 가장 커서 마지막에 한다.

## 준비

1. 팀원에게 시간을 알린다. 테스트 중에는 main 머지(배포)와 DB 작업을 멈춘다. 배포가 겹치면 원인을 나눌 수 없다.
2. 배치를 확인하고 캡처한다. api가 2a와 2c에 하나씩 있어야 한다.

   ```powershell
   kubectl get nodes -L topology.kubernetes.io/zone
   ```
   ```powershell
   kubectl get pods -n lms -o wide
   ```

3. 평상시 값을 1분 잰다. 실패가 0건이어야 시작한다.

   ```powershell
   python scripts/probe.py baseline --login --tutor --seconds 60
   ```

### 측정 방법

`scripts/probe.py`는 화면(web)과 과목 목록(api, 로그인 + DB 조회)을 1초마다, 튜터 고정 질문을 5초마다 호출한다. `/healthz`는 외부에 열려 있지 않아 과목 목록으로 대신한다. 테스트마다 별도 창에서 먼저 켜 둔다.

- **Enter**: 파드를 지운 순간처럼 시각을 남긴다
- **Ctrl+C**: 끝내고 실패 수와 중단 시간(첫 실패~마지막 실패)을 출력한다
- 결과는 `docs/failure-test/`에 CSV로 남는다. 계정 정보는 들어가지 않는다
- 튜터 질문은 모델 비용이 들고 로그인한 데모 수강생의 대화로 저장된다. 시험 중이 아닌 계정을 쓴다

## 1. api 파드 1개 종료

측정을 켠다.

```powershell
python scripts/probe.py pod-delete --login --tutor
```

다른 창에서 파드 하나를 지우고, 바로 측정 창에서 Enter를 누른다.

```powershell
kubectl delete pod -n lms <api 파드 하나>
```
```powershell
kubectl get pods -n lms -l app.kubernetes.io/name=api -o wide -w
```

새 파드가 `1/1`이 되고 1분 뒤 측정을 끝낸다. **기대:** 상태 확인 실패 0건, 새 파드가 같은 AZ에 다시 뜬다. 1분 안에 복구되면 Slack 알람은 오지 않는다.

## 2. HITL 재개(이의신청, 차단 신고)

강사 결정을 기다리는 동안 api와 review-worker 파드를 모두 새 것으로 바꾼다. 실제 재개는 review-worker가 한다.

1. 수강생 화면에서 신청한다.
   - 이의신청: 서술형 문제를 풀고 채점 결과에 이의신청
   - 차단 신고: 차단된 튜터 질문에서 신고
2. 강사 화면에 승인 대기로 나타날 때까지 기다린다.
3. api 파드를 하나 지우고, 새 파드가 `1/1`이 되면 나머지 하나도 지운다. 이어서 review-worker를 지운다.

   ```powershell
   kubectl delete pod -n lms -l app.kubernetes.io/name=review-worker
   ```

4. 모두 새 파드로 바뀐 뒤 강사 화면에서 결정한다.
5. Grafana → Explore → PostgreSQL에서 확인한다. 방금 결정한 건의 `n`이 **1**이고 `thread_id`가 신청 때와 같아야 한다.

   ```sql
   SELECT approval_type, approval_id, thread_id, action, count(*) AS n, max(created_at) AS at
   FROM lms_mvp.audit_logs WHERE action LIKE 'hitl.%'
   GROUP BY 1, 2, 3, 4 ORDER BY at DESC;
   ```
   ```sql
   SELECT job_type, subject_id, thread_id, status, attempts
   FROM lms_mvp.workflow_jobs ORDER BY created_at DESC LIMIT 4;
   ```

## 3. 롤백

web을 바로 앞 버전으로 배포한 것을 "잘못된 배포"로 보고 되돌린다. 없는 태그는 쓰지 않는다. Argo CD 동기화가 끝나지 않아 되돌린 커밋이 적용되지 않고, 화면에서 Terminate를 눌러야 한다.

1. `envs/values-aws.yaml`의 `web.image.tag`를 앞 버전으로 바꾸는 PR을 머지하고 배포를 기다린다. 앞 버전은 `git log --oneline -- envs/values-aws.yaml`의 `release(web)`에서 찾는다.
2. 측정을 켠다.

   ```powershell
   python scripts/probe.py rollback --login
   ```

3. GitHub의 PR 화면에서 **Revert**를 눌러 만든 PR을 머지하고, 바로 측정 창에서 Enter를 누른다.
4. 아래 이미지가 원래 태그로 바뀌고 파드가 `1/1`이 되면 다시 Enter를 누른다. 두 mark의 간격이 롤백 소요 시간이다.

   ```powershell
   kubectl get pods -n lms -l app.kubernetes.io/name=web -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image,READY:.status.containerStatuses[0].ready -w
   ```

Argo CD는 약 3분마다 Git을 확인한다. 화면에서 Refresh를 누르면 바로 시작하며, 눌렀다면 결과에 적는다.

## 4. 노드 1대 중지

**2a 노드**를 멈춘다. Prometheus와 Tempo의 볼륨이 2c에 있어 2c를 멈추면 관측이 함께 끊긴다. 시작 전에 web이 2c에 있는지 확인한다. 2a에 있으면 다시 뜰 때까지 화면도 끊긴다.

멈추는 동안의 예상 영향:

| 2a에 있는 것 | 영향 |
| --- | --- |
| api 1개 | ALB가 비정상으로 볼 때까지(약 30초) 요청 일부 실패 |
| MCP, review-worker, vision-worker | 다른 노드에 다시 뜰 때까지 중단 |
| Alertmanager, n8n | Slack 알람이 늦거나, 그사이 복구되면 오지 않을 수 있다 |
| 팀원 DB 터널 | 2a 노드를 거치면 끊긴다 |

1. 측정을 켠다.

   ```powershell
   python scripts/probe.py node-stop --login --tutor
   ```

2. 인스턴스 ID를 확인하고 멈춘 뒤, 바로 Enter를 누른다.

   ```powershell
   aws ec2 describe-instances --region ap-northeast-2 --filters "Name=tag:eks:cluster-name,Values=lms-1jo" "Name=availability-zone,Values=ap-northeast-2a" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].InstanceId" --output text
   ```
   ```powershell
   aws ec2 stop-instances --region ap-northeast-2 --force --instance-ids <인스턴스 ID>
   ```

3. 새 노드와 파드를 지켜본다. 노드 그룹이 멈춘 노드를 없애고 새로 만든다. 멈춘 인스턴스를 다시 켜지 않는다.

   ```powershell
   kubectl get nodes -L topology.kubernetes.io/zone -w
   ```

4. 새 노드가 `Ready`이고 모든 파드가 `Running`이면 측정을 끝낸다.
5. api 두 개가 모두 2c에 있으면 하나를 지워 2a로 보낸다. 파드는 저절로 옮겨 가지 않는다.
6. `terraform plan`이 No changes인지 확인하고, 팀원에게 새 인스턴스 ID를 알린다.

## 문제가 생기면

- 파드가 `Pending`: `kubectl describe pod -n lms <파드>`의 Events를 본다. 노드 1대에는 파드가 35개까지만 뜬다
- 10분이 지나도 새 노드가 없음: EC2 콘솔 → Auto Scaling 그룹 → 활동을 본다
- 서비스가 5분 넘게 복구되지 않으면 테스트를 멈추고 원인부터 찾는다

## 결과

| 테스트 | 시각 | 대상 | 상태 확인 실패 수 | 튜터 질문 실패 수 | 중단 시간 | 복구 결과 | 증거 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| api 파드 1개 종료 |  |  |  |  |  |  |  |
| HITL 재개(이의신청) |  |  | - | - | - |  |  |
| HITL 재개(차단 신고) |  |  | - | - | - |  |  |
| 롤백 |  |  |  | - |  |  |  |
| 워커 1대 장애 |  |  |  |  |  |  |  |
