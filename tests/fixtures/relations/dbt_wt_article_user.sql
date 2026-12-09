CREATE TABLE dbt_wt_article_user (
  user_id INTEGER NOT NULL,
  article_id INTEGER NOT NULL,
  PRIMARY KEY (user_id, article_id)
);
