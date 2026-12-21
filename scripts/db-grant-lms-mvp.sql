-- db-init.sql을 이미 실행한 DB에 lms_mvp 스키마 권한만 더한다. 한 번만 실행한다.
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
