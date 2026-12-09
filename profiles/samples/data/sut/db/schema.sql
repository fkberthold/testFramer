-- Two tables with a foreign key, so a reset has to handle the order.
CREATE TABLE people (
  id   serial PRIMARY KEY,
  name text NOT NULL UNIQUE
);
CREATE TABLE payments (
  id        serial PRIMARY KEY,
  person_id integer NOT NULL REFERENCES people (id),
  cents     bigint NOT NULL CHECK (cents >= 0)
);
