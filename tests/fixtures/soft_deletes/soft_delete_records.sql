CREATE TABLE soft_delete_records (
  id BIGINT NOT NULL PRIMARY KEY,
  name VARCHAR(120) NOT NULL,
  archived_at DATETIME NULL,
  updated_at DATETIME NULL
);
