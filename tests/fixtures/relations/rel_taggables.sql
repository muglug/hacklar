CREATE TABLE rel_taggables (
  tag_id BIGINT NOT NULL,
  taggable_type VARCHAR(40) NOT NULL,
  taggable_id BIGINT NOT NULL,
  PRIMARY KEY (tag_id, taggable_type, taggable_id)
);
