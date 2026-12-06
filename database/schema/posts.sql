CREATE TABLE posts (
  id BIGINT NOT NULL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  title VARCHAR(200) NOT NULL,
  rating DOUBLE,
  metadata JSON,
  FOREIGN KEY (user_id) REFERENCES users(id)
);
