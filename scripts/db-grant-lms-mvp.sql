-- db-init.sql을 이미 실행한 DB에 lms_mvp 스키마 권한만 더한다. 모든 문장이 멱등이라 다시 실행해도 된다.
-- lms DB에 마스터 계정(lms_admin)으로 접속해 실행한다. lms_admin이 lms_migrator의 멤버여야
-- AUTHORIZATION과 FOR ROLE을 쓸 수 있다(아래 GRANT가 그 역할).
--
--   psql "host=<rds_endpoint> user=lms_admin dbname=lms sslmode=require" -f scripts/db-grant-lms-mvp.sql

\set ON_ERROR_STOP on

GRANT lms_migrator TO lms_admin;

CREATE SCHEMA IF NOT EXISTS lms_mvp AUTHORIZATION lms_migrator;
GRANT USAGE ON SCHEMA lms_mvp TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator IN SCHEMA lms_mvp GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO lms_app;
ALTER DEFAULT PRIVILEGES FOR ROLE lms_migrator IN SCHEMA lms_mvp GRANT USAGE, SELECT ON SEQUENCES TO lms_app;

-- INFRA-10 Grafana(grafana_ro) 대시보드: llm_usage·harness_events 읽기. 다시 실행해도 된다.
GRANT USAGE ON SCHEMA lms_mvp TO grafana_ro;
GRANT SELECT ON lms_mvp.llm_usage, lms_mvp.harness_events TO grafana_ro;
