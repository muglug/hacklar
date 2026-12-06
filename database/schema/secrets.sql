CREATE TABLE secrets (
  secret_key VARCHAR(190) NOT NULL PRIMARY KEY,
  contents MEDIUMTEXT NOT NULL,
  labels TEXT,
  metadata TEXT
);
