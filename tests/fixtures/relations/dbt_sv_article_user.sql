CREATE TABLE dbt_sv_article_user (
  article_id VARCHAR(255) NOT NULL,
  user_id INTEGER NOT NULL,
  visible BOOLEAN NOT NULL DEFAULT 0,
  PRIMARY KEY (article_id, user_id)
);
