\set ON_ERROR_STOP on
\pset pager off
SET TIME ZONE 'UTC';
SET max_parallel_workers_per_gather=0;
SET jit=off;
SELECT version(),current_setting('shared_buffers') AS shared_buffers,
       current_setting('work_mem') AS work_mem, count(*) AS total,
       pg_size_pretty(pg_relation_size('booking')) AS heap FROM booking;
SELECT indexname,indexdef FROM pg_indexes WHERE tablename='booking' ORDER BY indexname;
SELECT room_id AS target FROM room WHERE room_code='P6-42' \gset
-- Одинаковые статистика и данные. Новый индекс в каждом опыте отменяется.
\echo STAGE base
\ir repeat.sql
\echo STAGE time
BEGIN;
CREATE INDEX p6_time ON booking(start_at);
SELECT pg_size_pretty(pg_relation_size('p6_time')) AS index_size;
\ir repeat.sql
ROLLBACK;
\echo STAGE brin
BEGIN;
CREATE INDEX p6_brin ON booking USING brin(start_at) WITH (pages_per_range=16);
SELECT pg_size_pretty(pg_relation_size('p6_brin')) AS index_size;
\ir repeat.sql
ROLLBACK;
\echo STAGE status
BEGIN;
CREATE INDEX p6_status ON booking(status,start_at);
SELECT pg_size_pretty(pg_relation_size('p6_status')) AS index_size;
\ir repeat.sql
ROLLBACK;
\echo STAGE room
BEGIN;
CREATE INDEX p6_room ON booking(room_id,start_at) INCLUDE(end_at);
SELECT pg_size_pretty(pg_relation_size('p6_room')) AS index_size;
\ir repeat.sql
ROLLBACK;
\echo STAGE combined
BEGIN;
CREATE INDEX p6_time ON booking(start_at);
CREATE INDEX p6_status ON booking(status,start_at);
CREATE INDEX p6_room ON booking(room_id,start_at) INCLUDE(end_at);
\ir repeat.sql
ROLLBACK;
\echo STAGE compact
BEGIN;
CREATE INDEX p6_brin ON booking USING brin(start_at) WITH (pages_per_range=16);
CREATE INDEX p6_status ON booking(status,start_at);
CREATE INDEX p6_room ON booking(room_id,start_at) INCLUDE(end_at);
\ir repeat.sql
ROLLBACK;
