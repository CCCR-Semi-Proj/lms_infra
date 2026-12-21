# AGENTS.md

이 저장소의 작업 규칙과 설계 결정은 모두 `CLAUDE.md`에 있다.
어떤 작업이든 시작하기 전에 `CLAUDE.md`를 처음부터 끝까지 읽고 그대로 따른다.
`CLAUDE.md`와 이 파일이 다르면 `CLAUDE.md`가 우선이다.

함께 읽을 파일:
- `docs/day1-runbook.md`: 첫 적용 순서와 체크리스트
- `terraform/`, `argocd/`, `charts/`, `envs/`: 현재 코드

`CLAUDE.md`를 읽지 못했거나 내용이 비어 있으면 작업을 멈추고 알린다.

## CLAUDE.md를 읽기 전에도 지킬 것

- `terraform apply`, `terraform destroy`를 실행하지 않는다. apply는 사람이 한다.
- 비밀값(비밀번호, 키, 토큰, 웹훅 URL)을 파일·커밋·로그에 남기지 않는다. 이 저장소는 공개다.
- AWS 계정 ID와 ARN(IRSA 역할, ACM, ECR 주소)은 비밀값이 아니므로 values·Application에 커밋해도 된다.
- 정해지지 않은 값(모델 ID, 예산 등. 목록은 CLAUDE.md)은 추측해서 채우지 말고 묻는다.
- main에 직접 커밋하지 않는다. 작업 번호 브랜치(`feat/T-Ixx-<이름>`)에서 작업한다.