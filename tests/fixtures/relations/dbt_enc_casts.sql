CREATE TABLE dbt_enc_casts (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  secret VARCHAR(1000) NULL,
  secret_array TEXT NULL,
  secret_json TEXT NULL,
  secret_object TEXT NULL,
  secret_collection TEXT NULL,
  secret_array_object TEXT NULL
);
