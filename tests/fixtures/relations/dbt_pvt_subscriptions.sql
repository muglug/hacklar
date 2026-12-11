CREATE TABLE dbt_pvt_subscriptions (
  user_id INTEGER NOT NULL,
  project_id INTEGER NOT NULL,
  status VARCHAR(255) NOT NULL,
  PRIMARY KEY (user_id, project_id)
);
