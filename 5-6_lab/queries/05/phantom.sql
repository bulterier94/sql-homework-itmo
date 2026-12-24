-- A
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
SELECT count(*) FROM room WHERE room_code IN ('P5-A','P5-B','P5-PH');
-- B
BEGIN;
SET TRANSACTION ISOLATION LEVEL :level;
INSERT INTO room(room_code,room_name,capacity) VALUES ('P5-PH','Новая комната',4);
COMMIT;
-- A
SELECT count(*) FROM room WHERE room_code IN ('P5-A','P5-B','P5-PH');
COMMIT;
