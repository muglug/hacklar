CREATE TABLE dbt_wa_taggables (
  taggable_type VARCHAR(255) NOT NULL,
  taggable_id INTEGER NOT NULL,
  tag_id INTEGER NOT NULL,
  type VARCHAR(255) NOT NULL,
  PRIMARY KEY (tag_id, taggable_id, taggable_type)
);
