CREATE TABLE dbt_bma_allocations (
  from_id INTEGER NOT NULL,
  to_id INTEGER NOT NULL,
  amount INTEGER NOT NULL,
  PRIMARY KEY (from_id, to_id)
);
