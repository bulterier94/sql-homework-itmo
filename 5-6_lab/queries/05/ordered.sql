-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT room_code FROM room WHERE room_code IN ('P5-A','P5-B') ORDER BY room_id FOR UPDATE;
-- B!
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT room_code FROM room WHERE room_code IN ('P5-A','P5-B') ORDER BY room_id FOR UPDATE;
-- A
UPDATE room SET capacity=capacity+1 WHERE room_code IN ('P5-A','P5-B');
COMMIT;
-- B
UPDATE room SET capacity=capacity+2 WHERE room_code IN ('P5-A','P5-B');
COMMIT;
SELECT capacity FROM room WHERE room_code IN ('P5-A','P5-B') ORDER BY room_code;
