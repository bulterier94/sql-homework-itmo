-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
INSERT INTO booking(booking_code,user_id,room_id,start_at,end_at)
SELECT 'P5-exclude-A-'||txid_current(), u.user_id, r.room_id,
       '2032-03-02 10:00+00', '2032-03-02 11:00+00'
FROM room r CROSS JOIN app_user u
WHERE r.room_code='P5-A' AND lower(u.email)='p5@example.test';
-- B!
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
INSERT INTO booking(booking_code,user_id,room_id,start_at,end_at)
SELECT 'P5-exclude-B-'||txid_current(), u.user_id, r.room_id,
       '2032-03-02 10:30+00', '2032-03-02 11:30+00'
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
      tstzrange('2032-03-02 10:00+00','2032-03-02 11:30+00','[)');
