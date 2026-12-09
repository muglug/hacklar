CREATE TABLE dbt_rwa_models (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  parent_id INTEGER NULL,
  relatable_type VARCHAR(255) NULL,
  relatable_id INTEGER NULL,
  is_admin BOOLEAN NOT NULL DEFAULT 0,
  label VARCHAR(255) NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL
);
