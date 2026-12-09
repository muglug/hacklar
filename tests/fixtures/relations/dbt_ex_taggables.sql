CREATE TABLE dbt_ex_taggables (
  tag_id INTEGER NOT NULL,
  taggable_id INTEGER NOT NULL,
  type VARCHAR(10) NOT NULL,
  taggable_type VARCHAR(255) NOT NULL,
  PRIMARY KEY (tag_id, taggable_id, taggable_type)
);
