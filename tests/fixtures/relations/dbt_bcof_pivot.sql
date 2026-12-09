CREATE TABLE dbt_bcof_pivot (
  source_id INTEGER NOT NULL,
  related_id INTEGER NOT NULL,
  PRIMARY KEY (source_id, related_id)
);
