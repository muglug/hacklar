CREATE TABLE dbt_sc_casts (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  array_attributes VARCHAR(255) NOT NULL,
  json_attributes VARCHAR(255) NOT NULL,
  object_attributes VARCHAR(255) NOT NULL,
  created_at DATETIME NULL,
  updated_at DATETIME NULL
);
