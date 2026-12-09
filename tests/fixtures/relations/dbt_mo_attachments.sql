CREATE TABLE dbt_mo_attachments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  attachable_type VARCHAR(255) NULL,
  attachable_id INTEGER NULL
);
