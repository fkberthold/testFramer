-- The same data for SQLite.
CREATE TABLE people (id integer PRIMARY KEY, name text NOT NULL UNIQUE);
CREATE TABLE payments (
  id integer PRIMARY KEY,
  person_id integer NOT NULL REFERENCES people (id),
  cents integer NOT NULL CHECK (cents >= 0)
);
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 100)
  INSERT INTO people (name) SELECT 'person ' || i FROM n;
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 10000)
  INSERT INTO payments (person_id, cents) SELECT 1 + (i % 100), i FROM n;
