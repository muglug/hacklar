CREATE TABLE dbt_dc_model2 (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  date_field DATE NULL,
  datetime_field DATETIME NULL,
  immutable_date_field DATE NULL,
  immutable_datetime_field DATETIME NULL,
  created_at TIMESTAMP NULL
);
