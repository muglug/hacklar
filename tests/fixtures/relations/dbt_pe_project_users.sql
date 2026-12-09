CREATE TABLE dbt_pe_project_users (
  user_id INTEGER NOT NULL,
  project_id INTEGER NOT NULL,
  permissions TEXT NULL,
  role VARCHAR(255) NULL,
  PRIMARY KEY (project_id, user_id)
);
