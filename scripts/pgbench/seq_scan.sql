-- pgbench script: random lookup on an UNINDEXED column (forces a sequential scan)
\set n random(1, 10000000)
SELECT * FROM users WHERE name = 'User ' || :n;
