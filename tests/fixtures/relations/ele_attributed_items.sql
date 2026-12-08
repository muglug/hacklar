CREATE TABLE ele_attributed_items (
  id BIGINT NOT NULL PRIMARY KEY,
  name VARCHAR(120) NOT NULL,
  secret VARCHAR(120),
  slug VARCHAR(120) NOT NULL,
  UNIQUE (slug)
);
