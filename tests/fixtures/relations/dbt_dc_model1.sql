CREATE TABLE dbt_dc_model1 (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  date_field DATE NULL,
  datetime_field DATETIME NULL,
  immutable_date_field DATE NULL,
  immutable_datetime_field DATETIME NULL
);
