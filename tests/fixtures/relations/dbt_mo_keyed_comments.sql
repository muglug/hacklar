CREATE TABLE dbt_mo_keyed_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  commentable_type VARCHAR(255) NOT NULL,
  commentable_id VARCHAR(255) NOT NULL
);
