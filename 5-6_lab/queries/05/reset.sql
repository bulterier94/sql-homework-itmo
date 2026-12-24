UPDATE room SET capacity=CASE room_code WHEN 'P5-A' THEN 10 ELSE 20 END
WHERE room_code IN ('P5-A','P5-B');
DELETE FROM room WHERE room_code='P5-PH';
