CREATE TABLE dbt_pvt_collaborators (
  user_id INTEGER NOT NULL,
  project_id INTEGER NOT NULL,
  permissions JSON NULL,
  PRIMARY KEY (user_id, project_id)
);
