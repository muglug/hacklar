CREATE TABLE dbt_bm_lazy_article_user (
  article_id INTEGER NOT NULL,
  user_id INTEGER NOT NULL,
  PRIMARY KEY (article_id, user_id)
);
