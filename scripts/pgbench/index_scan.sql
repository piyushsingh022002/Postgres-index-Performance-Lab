-- pgbench script: random lookup on the INDEXED email column (idx_users_email)
\set n random(1, 10000000)
SELECT * FROM users WHERE email = 'user' || :n || '@example.com';
