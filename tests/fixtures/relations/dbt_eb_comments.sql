CREATE TABLE dbt_eb_comments (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  post_id INTEGER NULL,
  body VARCHAR(255) NOT NULL,
  commentable_type VARCHAR(255) NULL,
  commentable_id INTEGER NULL
);
