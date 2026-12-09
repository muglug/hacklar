CREATE TABLE dbt_of_role_user (
  user_id INTEGER NOT NULL,
  role_id INTEGER NOT NULL,
  active BOOLEAN NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, role_id)
);
