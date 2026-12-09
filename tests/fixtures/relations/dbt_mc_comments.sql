CREATE TABLE dbt_mc_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  commentable_type VARCHAR(255) NOT NULL,
  commentable_id INTEGER NOT NULL
);
