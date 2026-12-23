-- 팀원 DB 편집 계정. lms DB에 마스터 계정(lms_admin)으로 접속한 psql에서 실행한다(docs/db-access.md).
-- 모든 문장이 멱등이라 다시 실행해도 된다. 비밀번호는 여기 적지 않고 실행 뒤 \password로 정한다.
--
--   \set member kim
--   \i db-editors.sql
--   \password db_kim
--
-- 회수: DROP ROLE db_kim;  (접속 중이면 먼저 SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = 'db_kim';)

\set ON_ERROR_STOP on

\if :{?member}
\else
  \echo 'member가 없습니다. 먼저 \\set member <이름> 을 실행하세요.'
  \quit
\endif

SELECT 'CREATE ROLE lms_editor NOLOGIN'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lms_editor') \gexec

BEGIN;
GRANT CONNECT ON DATABASE lms TO lms_editor;
GRANT USAGE ON SCHEMA lms_mvp TO lms_editor;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA lms_mvp TO lms_editor;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator IN SCHEMA lms_mvp
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO lms_editor;

-- 조회만: 감사 로그와 마이그레이션 버전
REVOKE INSERT, UPDATE, DELETE ON lms_mvp.audit_logs, lms_mvp.alembic_version, lms_mvp.checkpoint_migrations
  FROM lms_editor;

-- users: 비밀번호 해시는 읽지도 쓰지도 못한다. 역할 변경과 계정 추가·삭제는 관리자 화면에서 한다.
REVOKE ALL ON lms_mvp.users FROM lms_editor;
GRANT SELECT (user_id, email, name, role, active, last_login_at), UPDATE (email, name, active)
  ON lms_mvp.users TO lms_editor;
COMMIT;

\set role db_ :member
SELECT format('CREATE ROLE %I LOGIN CONNECTION LIMIT 5', :'role')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'role') \gexec
GRANT lms_editor TO :"role";
ALTER ROLE :"role" SET search_path = lms_mvp;
-- 커밋하지 않은 창을 열어 두거나 무거운 조회를 돌려 서비스를 막지 않게 한다
ALTER ROLE :"role" SET idle_in_transaction_session_timeout = '5min';
ALTER ROLE :"role" SET statement_timeout = '60s';

\echo '계정 준비 완료. 이어서 \\password 로 비밀번호를 정하세요:' :role
