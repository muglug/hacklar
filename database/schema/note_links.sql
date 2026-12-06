CREATE TABLE note_links (
  note_id BIGINT NOT NULL,
  linked_type VARCHAR(40) NOT NULL,
  linked_id BIGINT NOT NULL,
  PRIMARY KEY (note_id, linked_type, linked_id),
  FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE
);
