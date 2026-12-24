EXPLAIN (ANALYZE, BUFFERS)
SELECT booking_code, room_id, start_at, end_at FROM booking_monthly
WHERE start_at >= '2031-06-15 00:00+00' AND start_at < '2031-06-16 00:00+00';
