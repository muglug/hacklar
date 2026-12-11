CREATE TABLE dbt_cc_casting_table (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  address_line_one VARCHAR NOT NULL,
  address_line_two VARCHAR NOT NULL,
  amount INTEGER NOT NULL,
  string_field VARCHAR NOT NULL,
  created_at DATETIME,
  updated_at DATETIME
);
