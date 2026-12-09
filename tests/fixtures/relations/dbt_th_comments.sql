CREATE TABLE dbt_th_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  commentable_type VARCHAR(255) NOT NULL,
  commentable_id INTEGER NOT NULL
);
