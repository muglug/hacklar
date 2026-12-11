CREATE TABLE dbt_wpc_project_user (
  project_id INTEGER NOT NULL,
  user_id INTEGER NOT NULL,
  muted BOOLEAN NOT NULL DEFAULT 0,
  role VARCHAR(255) NULL,
  PRIMARY KEY (project_id, user_id)
);
