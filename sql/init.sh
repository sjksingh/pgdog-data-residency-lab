#!/bin/bash
# Runs once, when a region database is first created. REGION comes from docker-compose.yml.
set -euo pipefail
psql -v ON_ERROR_STOP=1 -U postgres -d postgres <<SQL
CREATE ROLE residency_app LOGIN PASSWORD 'residency_app';
CREATE DATABASE assess_lab OWNER residency_app;
SQL
psql -v ON_ERROR_STOP=1 -U residency_app -d assess_lab -v region="$REGION" -f /sql/schema.sql
