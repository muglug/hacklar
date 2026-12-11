CREATE TABLE dbt_pvt_taggables (
  tag_id INTEGER NOT NULL,
  taggable_id INTEGER NOT NULL,
  taggable_type VARCHAR(255) NOT NULL,
  PRIMARY KEY (tag_id, taggable_id, taggable_type)
);
