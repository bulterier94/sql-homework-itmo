-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
SELECT capacity FROM room WHERE room_code='P5-A';
-- B
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
UPDATE room SET capacity=11 WHERE room_code='P5-A';
COMMIT;
-- A
SELECT capacity FROM room WHERE room_code='P5-A';
COMMIT;
