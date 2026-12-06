CREATE TABLE notes (
  id BIGINT NOT NULL PRIMARY KEY,
  body VARCHAR(255) NOT NULL,
  subject_type VARCHAR(40),
  subject_id BIGINT,
  CHECK ((subject_type IS NULL) = (subject_id IS NULL))
);
