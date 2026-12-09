CREATE TABLE dbt_wa_pivot (
  post_id INTEGER NOT NULL,
  tag_id INTEGER NOT NULL,
  type VARCHAR(255) NOT NULL,
  PRIMARY KEY (post_id, tag_id)
);
