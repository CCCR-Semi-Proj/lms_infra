# 팀원 DB 접속

RDS는 인터넷에 공개하지 않는다. 팀원은 SSM 터널로 RDS 5432에만 접속하고, 각자의 DB 계정을 쓴다. 조회만 필요하면 Grafana를 쓴다.

| 대상 | 권한 |
| --- | --- |
| `lms_mvp`의 일반 테이블 | 조회·추가·수정·삭제 |
| `audit_logs`, `alembic_version`, `checkpoint_migrations` | 조회만 |
| `users` | `password_hash`를 뺀 열 조회, `email`·`name`·`active` 수정 |
| 테이블 구조 변경 | 불가(백엔드 마이그레이션으로만) |

## 관리자: 팀원 추가

1. `terraform/terraform.tfvars`에 이름을 넣고 plan을 확인한 뒤 apply한다. 이름은 영문 소문자로 쓴다.

   ```hcl
   db_editors = ["kim"]
   ```

2. IAM 콘솔에서 사용자 `lms-1jo-db-kim`의 액세스 키를 만들어 본인에게 따로 전달한다. 저장소, 메신저 단체방, 노션에 적지 않는다.

3. 편집을 열기 전에 스냅샷을 만든다.

   ```powershell
   aws rds create-db-snapshot --region ap-northeast-2 --db-instance-identifier lms-1jo --db-snapshot-identifier lms-1jo-before-team-edit
   ```

4. 임시 psql 파드에서 DB 계정을 만든다. `<rds_endpoint>`는 `terraform output rds_endpoint`, 마스터 비밀번호는 Secrets Manager에서 확인한다.

   ```powershell
   kubectl run psql-admin -n lms --image=postgres:18 --restart=Never --command -- sleep 3600
   kubectl cp scripts/db-editors.sql lms/psql-admin:/tmp/db-editors.sql
   kubectl exec -it -n lms psql-admin -- psql "host=<rds_endpoint> user=lms_admin dbname=lms sslmode=require"
   ```

   psql 안에서 실행한다. `\password`가 새 비밀번호를 물어본다.

   ```
   \set member kim
   \i /tmp/db-editors.sql
   \password db_kim
   \q
   ```

   끝나면 파드를 지운다.

   ```powershell
   kubectl delete pod psql-admin -n lms
   ```

5. 첫 팀원을 추가했을 때 한 번, 팀원 키로 서버 접속(셸)이 거부되는지 확인한다. `AccessDeniedException`이 나와야 한다.

   ```powershell
   aws ssm start-session --profile lms-db --region ap-northeast-2 --target <인스턴스 ID>
   ```

## 관리자: 회수

1. `db_editors`에서 이름을 빼고 apply한다(IAM 사용자와 액세스 키가 함께 삭제된다).
2. psql에서 `DROP ROLE db_kim;`을 실행한다. 접속 중이면 `scripts/db-editors.sql` 위쪽의 회수 설명을 따른다.

## 팀원: 접속 방법

1. AWS CLI v2와 [Session Manager 플러그인](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)을 설치한다.

2. 받은 액세스 키를 등록한다. 리전은 `ap-northeast-2`다.

   ```powershell
   aws configure --profile lms-db
   ```

3. 거쳐 갈 노드의 인스턴스 ID를 찾는다. 노드가 바뀌면 ID도 바뀌므로 접속이 안 되면 다시 찾는다.

   ```powershell
   aws ec2 describe-instances --profile lms-db --region ap-northeast-2 --filters "Name=tag:eks:cluster-name,Values=lms-1jo" "Name=instance-state-name,Values=running" --query "Reservations[].Instances[].InstanceId" --output text
   ```

4. 터널을 연다. 쓰는 동안 이 창을 닫지 않는다.

   ```powershell
   aws ssm start-session --profile lms-db --region ap-northeast-2 --target <인스턴스 ID> --document-name lms-1jo-db-tunnel
   ```

5. DBeaver 등에서 접속한다.

   | 항목 | 값 |
   | --- | --- |
   | Host / Port | `localhost` / `15432` |
   | Database | `lms` |
   | Username | `db_<이름>` |
   | SSL mode | `require` |

## 편집할 때

- 운영 DB다. 자동 커밋을 끄고, `UPDATE`·`DELETE` 전에 같은 조건으로 `SELECT`해 대상 행을 확인한 뒤 커밋한다.
- 커밋하지 않고 5분이 지나면 연결이 끊기고 변경은 취소된다. 60초가 넘는 쿼리도 취소된다.
- 하네스 규칙, 모델 설정, 사용자 역할은 관리자 화면에서 바꾼다. DB에서 바꾸면 감사 로그에 남지 않는다.
- `users`는 `SELECT *`가 거부된다. 필요한 열을 적는다: `SELECT user_id, email, name, role, active FROM users;`
