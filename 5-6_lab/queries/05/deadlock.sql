-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
UPDATE room SET capacity=capacity+1 WHERE room_code='P5-A';
-- B
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
UPDATE room SET capacity=capacity+2 WHERE room_code='P5-B';
-- A!
UPDATE room SET capacity=capacity+1 WHERE room_code='P5-B';
-- B
UPDATE room SET capacity=capacity+2 WHERE room_code='P5-A';
-- A
COMMIT;
-- B
COMMIT;
-- A
SELECT capacity FROM room WHERE room_code IN ('P5-A','P5-B') ORDER BY room_code;
