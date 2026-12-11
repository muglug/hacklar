CREATE TABLE dbt_pvt_contributors (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL,
  project_id INTEGER NOT NULL,
  permissions JSON NULL
);
