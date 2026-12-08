CREATE TABLE dbt_custom_events (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  custom_attribute BOOLEAN NULL,
  observer_attribute BOOLEAN NULL
);
