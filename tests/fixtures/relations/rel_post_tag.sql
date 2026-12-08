CREATE TABLE rel_post_tag (
  post_id BIGINT NOT NULL,
  tag_id BIGINT NOT NULL,
  flag VARCHAR(40) NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL,
  PRIMARY KEY (post_id, tag_id)
);
