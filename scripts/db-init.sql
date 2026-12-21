-- T-I05 DB 초기화. lms DB(Terraform이 생성)에 마스터 계정(lms_admin)으로 접속해 1회 실행한다.
-- 비밀번호는 저장소에 넣지 않고 psql 변수로 넘긴다.
--
--   psql "host=<rds_endpoint> user=lms_admin dbname=lms sslmode=require" \
--     -v migrator_pw=... -v app_pw=... -v litellm_pw=... -v grafana_pw=... \
--     -f scripts/db-init.sql
--
-- 같은 비밀번호를 Secrets Manager의 lms/db-migrator, lms/db, lms/db-litellm, lms/db-grafana에 넣는다.

\set ON_ERROR_STOP on

CREATE EXTENSION IF NOT EXISTS vector;

CREATE ROLE lms_migrator LOGIN PASSWORD :'migrator_pw';
CREATE ROLE lms_app      LOGIN PASSWORD :'app_pw';
CREATE ROLE litellm      LOGIN PASSWORD :'litellm_pw';
CREATE ROLE grafana_ro   LOGIN PASSWORD :'grafana_pw';

-- LiteLLM 전용 DB. 마스터가 소유자를 지정하려면 해당 역할의 멤버여야 한다.
GRANT litellm TO lms_admin;
-- lms_migrator 소유 스키마를 만들고 FOR ROLE lms_migrator 기본 권한을 걸려면 멤버여야 한다.
GRANT lms_migrator TO lms_admin;
CREATE DATABASE litellm OWNER litellm;

-- lms DB: 마이그레이션 계정이 스키마를 만들고, 앱 계정은 읽기·쓰기만 한다.
GRANT CONNECT, CREATE ON DATABASE lms TO lms_migrator;
GRANT CONNECT ON DATABASE lms TO lms_app, grafana_ro;

-- lms_migrator가 앞으로 만드는 테이블·시퀀스에 대한 기본 권한
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator
  GRANT USAGE, SELECT ON SEQUENCES TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator
  GRANT SELECT ON TABLES TO grafana_ro;

-- 주의: 스키마(learning, assessment, harness, exam, rag, ops, langgraph)는 lms_migrator가
-- Alembic으로 만들고, 각 스키마에 GRANT USAGE ON SCHEMA ... TO lms_app, grafana_ro 를 함께 실행한다.
-- LangGraph PostgresSaver의 setup()이 테이블을 만들려면 langgraph 스키마에 lms_app의 CREATE 권한이 필요하다.

-- lms_mvp 스키마(백엔드 Alembic -x schema=lms_mvp): lms_migrator 소유, lms_app은 읽기·쓰기만.
CREATE SCHEMA IF NOT EXISTS lms_mvp AUTHORIZATION lms_migrator;
GRANT USAGE ON SCHEMA lms_mvp TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator IN SCHEMA lms_mvp GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator IN SCHEMA lms_mvp GRANT USAGE, SELECT ON SEQUENCES TO lms_app;
