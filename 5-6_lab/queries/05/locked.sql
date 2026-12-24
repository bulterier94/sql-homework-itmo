-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT reserve_locked('P5-locked-A-'||txid_current(), u.user_id, r.room_id,
       '2032-03-01 10:00+00', '2032-03-01 11:00+00') IS NOT NULL
FROM room r CROSS JOIN app_user u
WHERE r.room_code='P5-A' AND lower(u.email)='p5@example.test';
-- B!
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT reserve_locked('P5-locked-B-'||txid_current(), u.user_id, r.room_id,
       '2032-03-01 10:30+00', '2032-03-01 11:30+00') IS NOT NULL
FROM room r CROSS JOIN app_user u
WHERE r.room_code='P5-A' AND lower(u.email)='p5@example.test';
-- A
COMMIT;
-- B
COMMIT;
-- A
SELECT count(*) FROM booking b JOIN room r USING(room_id)
WHERE r.room_code='P5-A' AND status IN ('pending','confirmed')
  AND tstzrange(start_at,end_at,'[)') &&
      tstzrange('2032-03-01 10:00+00','2032-03-01 11:30+00','[)');
