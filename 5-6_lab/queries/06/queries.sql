\echo Q1
EXPLAIN (ANALYZE, BUFFERS)
SELECT booking_code, room_id, start_at, end_at
FROM booking
WHERE start_at >= '2031-06-15 00:00+00' AND start_at < '2031-06-16 00:00+00';

\echo Q2
EXPLAIN (ANALYZE, BUFFERS)
SELECT booking_code, user_id, start_at
FROM booking
WHERE status='cancelled'
  AND start_at >= '2031-06-01 00:00+00' AND start_at < '2031-07-01 00:00+00';

\echo Q3
EXPLAIN (ANALYZE, BUFFERS)
SELECT room_id, count(*) AS bookings, sum(end_at-start_at) AS duration
FROM booking
WHERE room_id = :target
  AND start_at >= '2031-01-01 00:00+00' AND start_at < '2032-01-01 00:00+00'
GROUP BY room_id;
