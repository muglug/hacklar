CREATE TABLE dbt_pwt_role_user (
  user_id INTEGER NOT NULL,
  role_id INTEGER NOT NULL,
  notes TEXT NOT NULL,
  created_at DATETIME NULL,
  PRIMARY KEY (user_id, role_id)
);
