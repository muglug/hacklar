CREATE TABLE dbt_cof_children (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  parent_id INTEGER NOT NULL,
  attr VARCHAR(255) NOT NULL,
  val VARCHAR(255) NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL,
  UNIQUE (parent_id, attr)
);
