-- 100 people and 10,000 payments. Totals are fixed, so tests can assert them.
INSERT INTO people (name) SELECT 'person ' || n FROM generate_series(1, 100) AS n;
INSERT INTO payments (person_id, cents)
  SELECT 1 + (n % 100), n FROM generate_series(1, 10000) AS n;
