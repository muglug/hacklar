CREATE TABLE dbt_pi_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  commentable_id INTEGER NOT NULL,
  commentable_type VARCHAR(255) NOT NULL,
  user_id INTEGER NOT NULL,
  body TEXT NOT NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL
);
