-- =====================================================================
-- 04_write_cost.sql — what every extra index costs on INSERT / UPDATE / DELETE
-- ---------------------------------------------------------------------
-- For 0, 1, 3 and 5 secondary indexes, this script:
--   * inserts 1,000,000 rows
--   * updates 200,000 rows (changing an indexed column when it is indexed)
--   * deletes 200,000 rows
-- and reports timings plus total on-disk size (table + indexes).
-- Runtime: ~1–3 minutes.
-- =====================================================================
\set ON_ERROR_STOP on
SET client_min_messages = notice;

DROP TABLE IF EXISTS write_cost_results;
CREATE TABLE write_cost_results (
    indexes        INT,
    insert_1m_s    NUMERIC(8,2),
    update_200k_s  NUMERIC(8,2),
    delete_200k_s  NUMERIC(8,2),
    total_size     TEXT
);

DO $$
DECLARE
    n        INT;
    j        INT;
    cols     TEXT[] := ARRAY['email', 'age', 'city', 'created_at', 'name'];
    t0       TIMESTAMPTZ;
    t_ins    NUMERIC;
    t_upd    NUMERIC;
    t_del    NUMERIC;
    tbl      TEXT;
BEGIN
    FOREACH n IN ARRAY ARRAY[0, 1, 3, 5] LOOP
        tbl := 'w' || n;
        EXECUTE format('DROP TABLE IF EXISTS %I', tbl);
        EXECUTE format('CREATE TABLE %I (id BIGINT, name TEXT, email TEXT, age INT,
                                         city TEXT, created_at TIMESTAMP)', tbl);
        FOR j IN 1..n LOOP
            EXECUTE format('CREATE INDEX ON %I (%I)', tbl, cols[j]);
        END LOOP;

        t0 := clock_timestamp();
        EXECUTE format($q$
            INSERT INTO %I
            SELECT i, 'User ' || i, md5(i::text) || '@example.com', 20 + (i %% 40),
                   'city' || (i %% 500), now() - make_interval(secs => i)
            FROM generate_series(1, 1000000) AS i $q$, tbl);
        t_ins := extract(epoch FROM clock_timestamp() - t0);

        t0 := clock_timestamp();
        EXECUTE format($q$UPDATE %I SET city = 'x' || city WHERE id <= 200000$q$, tbl);
        t_upd := extract(epoch FROM clock_timestamp() - t0);

        t0 := clock_timestamp();
        EXECUTE format($q$DELETE FROM %I WHERE id > 800000$q$, tbl);
        t_del := extract(epoch FROM clock_timestamp() - t0);

        INSERT INTO write_cost_results
        VALUES (n, t_ins, t_upd, t_del, pg_size_pretty(pg_total_relation_size(tbl)));

        RAISE NOTICE 'indexes=%  insert=%s  update=%s  delete=%s', n,
            round(t_ins, 2), round(t_upd, 2), round(t_del, 2);
    END LOOP;
END $$;

\echo '--- Write cost vs number of indexes ---'
SELECT * FROM write_cost_results ORDER BY indexes;

-- Note: DELETE looks cheap because PostgreSQL only marks heap tuples dead.
-- Removing their index entries is deferred to VACUUM, so the work still happens later.

DROP TABLE w0, w1, w3, w5;
