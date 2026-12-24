\set ON_ERROR_STOP on
\pset pager off
BEGIN;
SET LOCAL TIME ZONE 'UTC';
SET LOCAL max_parallel_workers_per_gather=0;
SET LOCAL jit=off;
-- Аналитическая копия без ключей, внешних ссылок и триггеров рабочей таблицы.
CREATE TEMP TABLE booking_monthly (LIKE booking) PARTITION BY RANGE(start_at);
DO $$
DECLARE d date;
BEGIN
    FOR i IN 0..11 LOOP
        d := date '2031-01-01' + make_interval(months=>i);
        EXECUTE format('CREATE TEMP TABLE %I PARTITION OF booking_monthly
                        FOR VALUES FROM (%L) TO (%L)',
                       'bm_'||to_char(d,'YYYY_MM'), d, (d + interval '1 month')::date);
    END LOOP;
END $$;
INSERT INTO booking_monthly SELECT * FROM booking WHERE booking_code LIKE 'P6-B-%';
ANALYZE booking_monthly;
SELECT tableoid::regclass AS part, count(*) FROM booking_monthly GROUP BY 1 ORDER BY 1;
SET LOCAL enable_partition_pruning=off;
\echo PRUNING_OFF
\ir month_query.sql
SET LOCAL enable_partition_pruning=on;
\echo PRUNING_ON
\ir month_query.sql
ROLLBACK;
