-- Residency data model, identical on every region database except the CHECK value.
-- psql variable :region is 'us', 'apac' or 'eu' (set by init.sh).
--
--   answers           SHARDED by region  customer data, must stay in its home region
--   questions         OMNISHARDED        questionnaire catalogue, same copy everywhere
--   tenant_directory  OMNISHARDED        tenant_id -> home region (ids only, no names)

CREATE TABLE questions (
  id        uuid PRIMARY KEY,
  code      text NOT NULL UNIQUE,
  category  text NOT NULL,
  prompt    text NOT NULL
);

CREATE TABLE tenant_directory (
  tenant_id uuid PRIMARY KEY,
  region    text NOT NULL CHECK (region IN ('us', 'apac', 'eu')),
  UNIQUE (tenant_id, region)                 -- target for the composite foreign key
);

CREATE TABLE answers (
  region      text        NOT NULL CHECK (region = :'region'),  -- this database accepts only its own region
  tenant_id   uuid        NOT NULL,
  id          uuid        NOT NULL DEFAULT gen_random_uuid(),
  question_id uuid        NOT NULL,
  output      text        NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, id),
  CONSTRAINT answers_question_fk      FOREIGN KEY (question_id)       REFERENCES questions (id),
  CONSTRAINT answers_tenant_region_fk FOREIGN KEY (tenant_id, region) REFERENCES tenant_directory (tenant_id, region)
);
CREATE INDEX answers_question_id_idx ON answers (question_id);

-- Shared reference data: the same rows on every database (verified by checksum in 02-data-model.sh).
INSERT INTO questions (id, code, category, prompt) VALUES
  ('a0000000-0000-4000-8000-000000000001', 'IAM-01', 'Access control',    'Is MFA enforced for all administrative access?'),
  ('a0000000-0000-4000-8000-000000000002', 'ENC-01', 'Encryption',        'Is customer data encrypted at rest?'),
  ('a0000000-0000-4000-8000-000000000003', 'LOG-01', 'Logging',           'Are security logs retained for at least 12 months?'),
  ('a0000000-0000-4000-8000-000000000004', 'VND-01', 'Vendor management', 'Do you assess the security of critical vendors yearly?'),
  ('a0000000-0000-4000-8000-000000000005', 'IR-01',  'Incident response', 'Is there a tested incident response plan?');

INSERT INTO tenant_directory (tenant_id, region) VALUES
  ('11111111-0000-4000-8000-000000000001', 'us'),
  ('11111111-0000-4000-8000-000000000002', 'us'),
  ('22222222-0000-4000-8000-000000000001', 'apac'),
  ('22222222-0000-4000-8000-000000000002', 'apac'),
  ('33333333-0000-4000-8000-000000000001', 'eu'),
  ('33333333-0000-4000-8000-000000000002', 'eu');
