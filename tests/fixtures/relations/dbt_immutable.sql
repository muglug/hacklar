CREATE TABLE dbt_immutable (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  date_field DATE NULL,
  datetime_field DATETIME NULL
);
