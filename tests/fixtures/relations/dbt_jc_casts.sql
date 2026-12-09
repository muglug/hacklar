CREATE TABLE dbt_jc_casts (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  basic_string_as_json_field TEXT NULL,
  json_string_as_json_field TEXT NULL,
  array_as_json_field TEXT NULL,
  object_as_json_field TEXT NULL,
  collection_as_json_field TEXT NULL
);
