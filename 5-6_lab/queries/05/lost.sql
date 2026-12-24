-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
SELECT capacity AS old_a FROM room WHERE room_code='P5-A' \gset
SELECT :old_a;
-- B
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
SELECT capacity AS old_b FROM room WHERE room_code='P5-A' \gset
SELECT :old_b;
UPDATE room SET capacity=:old_b+2 WHERE room_code='P5-A';
COMMIT;
-- A
UPDATE room SET capacity=:old_a+1 WHERE room_code='P5-A';
-- A
COMMIT;
SELECT capacity FROM room WHERE room_code='P5-A';
