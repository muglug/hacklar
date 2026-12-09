CREATE TABLE dbt_mo_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  name VARCHAR(255) NULL,
  commentable_type VARCHAR(255) NULL,
  commentable_id INTEGER NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL
);
