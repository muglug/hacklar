CREATE TABLE dbt_pi_likes (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  likeable_id INTEGER NOT NULL,
  likeable_type VARCHAR(255) NOT NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL
);
