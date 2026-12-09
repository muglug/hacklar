CREATE TABLE dbt_enum_casts (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  string_status VARCHAR(100) NULL,
  string_status_collection TEXT NULL,
  string_status_array TEXT NULL,
  integer_status INTEGER NULL,
  integer_status_collection TEXT NULL,
  integer_status_array TEXT NULL,
  non_enum_status VARCHAR(100) NULL
);
