# Практика 5. Транзакции и конкурентный доступ

На PostgreSQL 16.12 выполнено 17 сценариев в двух отдельных сеансах psql. Из них 12 проверяют аномалии, три показывают атомарное обновление, взаимную блокировку и её устранение, ещё два проверяют защиту бронирований. [Протокол запуска](results/concurrency.txt) содержит результаты запросов и коды SQLSTATE.

## Как повторить

После запуска БД из [README](../README.md) выполнить из корня проекта в Git Bash

```bash
python queries/05/run.py
docker compose logs db | grep -A 8 "deadlock detected"
```

Скрипт открывает два процесса psql через Docker Compose. Для локального сервера с настроенными переменными PGHOST, PGPORT, PGUSER и PGDATABASE предусмотрен ключ `--local`. Ожидание блокировки подтверждается через `pg_blocking_pids`. При неожиданных результатах скрипт завершается с ошибкой.

Для ручного повтора открыть два терминала, в каждом выполнить

```bash
docker compose exec db psql -X -U app -d coworking
```

В сеансе A один раз выполнить `\i /labs/05/setup.sql`. Он создаёт пользователя, помещения, тариф и функцию бронирования, а также отменяет активные тестовые брони P5 прошлого запуска. Перед каждым опытом выполнить в A `\i /labs/05/reset.sql`. Это вернёт вместимость комнат к 10 и 20 и удалит тестовую комнату P5-PH. Перед повтором опытов по бронированию снова выполнить `setup.sql`.

В обоих сеансах задать переменную `\set level 'READ COMMITTED'`. Далее копировать блоки из соответствующего файла по порядку. Метка `-- A` или `-- B` указывает терминал. У меток с `!` запрос будет ждать, поэтому сразу перейти к следующему блоку в другом терминале. Весь файл сценария рассчитан на два соединения. После ожидаемой ошибки `COMMIT` в прерванной транзакции вернёт `ROLLBACK`.

## 1. Уровни изоляции

Пример первого опыта с явным указанием уровня изоляции приведён ниже. Перед каждым повтором меняю уровень в обоих сеансах.

**Шаг 1. Сеанс A** получает 10.

```sql
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT capacity FROM room WHERE room_code='P5-A';
```

**Шаг 2. Сеанс B** изменяет строку и фиксирует результат.

```sql
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
UPDATE room SET capacity=11 WHERE room_code='P5-A';
COMMIT;
```

**Шаг 3. Сеанс A** повторяет запрос в исходной транзакции и получает 11.

```sql
SELECT capacity FROM room WHERE room_code='P5-A';
COMMIT;
```

| Опыт | Действия A и B | Что проверяю |
|---|---|---|
| [Неповторяемое чтение](../queries/05/read.sql) | A читает 10. B записывает 11 и фиксирует. A читает ту же строку | Изменилось ли значение |
| [Фантомное чтение](../queries/05/phantom.sql) | A считает комнаты с кодами P5-A, P5-B, P5-PH. B добавляет P5-PH и фиксирует. A повторяет подсчёт | Изменился ли набор строк |
| [Потерянное обновление](../queries/05/lost.sql) | Оба сохраняют 10 через `\gset`. B записывает 10 + 2 и фиксирует. A пытается записать 10 + 1 | Сохранилась ли прибавка B |

| Уровень в A и B | Два чтения A | Два подсчёта A | Запись A и итоговая вместимость |
|---|---|---|---|
| READ UNCOMMITTED | 10 → 11 | 2 → 3 | Успех, 11 |
| READ COMMITTED | 10 → 11 | 2 → 3 | Успех, 11 |
| REPEATABLE READ | 10 → 10 | 2 → 2 | Ошибка 40001, осталось 12 |
| SERIALIZABLE | 10 → 10 | 2 → 2 | Ошибка 40001, осталось 12 |

В PostgreSQL READ UNCOMMITTED ведёт себя как READ COMMITTED. Каждый запрос видит изменения, зафиксированные до его начала. Поэтому второй SELECT видит и исправленную строку, и добавленную комнату.

Начиная с REPEATABLE READ оба чтения используют один снимок данных. В PostgreSQL это устраняет и неповторяемое чтение, и фантомы. В третьем опыте сервер отклоняет попытку переписать строку, изменённую после получения снимка. SERIALIZABLE также контролирует зависимости между транзакциями, которые могут сделать результат несовместимым с последовательным выполнением.

**Почему 12 вместо 13.** Изменение A откатилось. После `40001` следует повторить всю транзакцию A с новым чтением. Тогда она прочитает 12 и запишет 13. При READ COMMITTED обе записи проходят, но A перезаписывает результат B устаревшим значением.

Для счётчика достаточно [атомарного обновления](../queries/05/atomic.sql) `SET capacity=capacity+1`. В проверке A прибавляет 1 и удерживает строку. B ждёт завершения A, затем прибавляет 2 к актуальному значению 11. Итог равен 13 уже на READ COMMITTED.

## 2. Взаимная блокировка

В [deadlock.sql](../queries/05/deadlock.sql) обе транзакции работают на READ COMMITTED.

| Шаг | A, процесс 17 | B, процесс 19 |
|---|---|---|
| 1 | Прибавляет 1 к P5-A | Прибавляет 2 к P5-B |
| 2 | Пытается изменить P5-B и ждёт B | Удерживает P5-B |
| 3 | Удерживает P5-A | Пытается изменить P5-A и ждёт A |
| 4 | Получает 40P01, изменения откатываются | Завершает UPDATE и COMMIT |

Фрагмент [журнала сервера](results/deadlock.log) показывает цикл ожидания.

```text
ERROR:  deadlock detected
DETAIL:  Process 17 waits for ShareLock on transaction 812; blocked by process 19.
         Process 19 waits for ShareLock on transaction 811; blocked by process 17.
```

В этом запуске сервер прервал A. Обе прибавки B сохранились, поэтому вместимость стала 12 и 22. При повторе сервер может прервать B, тогда получится 11 и 21.

В [исправленном сценарии](../queries/05/ordered.sql) обе транзакции сначала захватывают строки в одинаковом порядке.

```sql
SELECT room_code FROM room
WHERE room_code IN ('P5-A','P5-B')
ORDER BY room_id FOR UPDATE;
```

B ждала A до получения первой строки. Цикла не возникло, обе прибавки сохранились, результат составил 13 и 23. При `40P01` приложение может повторить целую транзакцию с ограниченным числом попыток.

## 3. Защита от двойной брони

Для комнаты P5-A сеанс A запрашивает 10:00–11:00, B запрашивает 10:30–11:30 UTC. Первая проверка проходит 1 марта 2032 года, вторая — 2 марта. В обеих проверках B начинает запись до фиксации A. Учитываются статусы `pending` и `confirmed`.

**Блокировка комнаты.** [Функция reserve_locked](../queries/05/setup.sql) выполняет `SELECT ... FOR UPDATE` через PL/pgSQL `PERFORM`. Строка комнаты существует даже при пустом расписании. Если блокировать только найденные брони, при пустом результате обе транзакции смогут продолжить. После захвата комнаты отдельная команда функции на READ COMMITTED проверяет пересечение интервалов. В [опыте](../queries/05/locked.sql) A получает идентификатор брони, B ждёт, видит зафиксированную бронь и получает NULL. Существующее ограничение EXCLUDE остаётся страховкой. Вторая попытка завершается до INSERT.

**Ограничение EXCLUDE.** В [опыте](../queries/05/exclude.sql) обе сессии сразу вставляют строки. В [схеме](../schema.sql) действует следующее правило.

```sql
EXCLUDE USING gist (
    room_id WITH =, tstzrange(start_at, end_at, '[)') WITH &&
) WHERE (status IN ('pending', 'confirmed'))
```

B ждёт завершения A. После COMMIT в A сервер возвращает B `23P01` с именем ограничения `booking_no_overlap`. [Приложение](../booking.py) обрабатывает именно этот конфликт после отката и предлагает выбрать другое время. Остальные ошибки передаются вызывающему коду. Правая граница интервала открыта, поэтому бронь с 11:00 разрешена.

| Критерий | FOR UPDATE и проверка | EXCLUDE |
|---|---|---|
| Что ждёт | Все вызовы для одной комнаты, даже с разными интервалами | В опыте ждёт вставка пересекающегося интервала |
| Пропускная способность | Одна комната обслуживается последовательно | Для разных интервалов одной комнаты возможна параллельная запись |
| Сложность | Нужен единый порядок блокировок и общий путь записи | Нужны GiST, btree_gist и обработка 23P01 |
| Результат | 1 активная бронь, B получила NULL | 1 активная бронь, вставка B отклонена |

Вывод о пропускной способности основан на характере блокировок. Число транзакций в секунду не измерялось. Для коворкинга я выбрал EXCLUDE, поскольку оно защищает и прямые INSERT, и переносы брони через UPDATE. В этой схеме триггер цены дополнительно берёт совместимые блокировки FOR SHARE на комнату и тариф.

### Проверка приложения

Сразу после `run.py` выполнить команды из корня проекта. [Первый вызов](results/app.txt) сообщает о конфликте, второй создаёт соседнюю бронь. При следующем вызове тот же соседний интервал уже занят.

```bash
python -m pip install -r requirements.txt
python booking.py
python booking.py --start "2032-03-02 11:00+00" --end "2032-03-02 12:00+00"
```


### Результат работы

```bash
bulterier04@DESKTOP-M20FOQ0 MINGW64 ~/Desktop/university/itmo_1/sql/5-6
$ python queries/05/run.py
A 1364
B 1371

read | READ UNCOMMITTED
  A 00000 10
  B 00000 
  A 00000 11
  PASS

phantom | READ UNCOMMITTED
  A 00000 2
  B 00000 
  A 00000 3
  PASS

lost | READ UNCOMMITTED
  A 00000 10
  B 00000 10
  A 00000 
  A 00000 11
  PASS

read | READ COMMITTED
  A 00000 10
  B 00000 
  A 00000 11
  PASS

phantom | READ COMMITTED
  A 00000 2
  B 00000 
  A 00000 3
  PASS

lost | READ COMMITTED
  A 00000 10
  B 00000 10
  A 00000 
  A 00000 11
  PASS

read | REPEATABLE READ
  A 00000 10
  B 00000 
  A 00000 10
  PASS

phantom | REPEATABLE READ
  A 00000 2
  B 00000 
  A 00000 2
  PASS

lost | REPEATABLE READ
  A 00000 10
  B 00000 10
ERROR:  40001: could not serialize access due to concurrent update
LOCATION:  GetTupleForTrigger, trigger.c:3431
  A 40001 
  A 00000 12
  PASS

read | SERIALIZABLE
  A 00000 10
  B 00000 
  A 00000 10
  PASS

phantom | SERIALIZABLE
  A 00000 2
  B 00000 
  A 00000 2
  PASS

lost | SERIALIZABLE
  A 00000 10
  B 00000 10
ERROR:  40001: could not serialize access due to concurrent update
LOCATION:  GetTupleForTrigger, trigger.c:3431
  A 40001 
  A 00000 12
  PASS

atomic | READ COMMITTED
  A 00000 
  B waits for A (pg_blocking_pids)
  A 00000 
  B 00000 
  B 00000 13
  PASS

deadlock | READ COMMITTED
  A 00000 
  B 00000 
  A waits for B (pg_blocking_pids)
ERROR:  40P01: deadlock detected
DETAIL:  Process 1364 waits for ShareLock on transaction 839; blocked by process 1371.
Process 1371 waits for ShareLock on transaction 838; blocked by process 1364.
HINT:  See server log for query details.
CONTEXT:  while locking tuple (0,24) in relation "room"
LOCATION:  DeadLockReport, deadlock.c:1130
  B 00000 
  A 40P01 
  A 00000 
  B 00000 
  A 00000 12 | 22
  PASS

ordered | READ COMMITTED
  A 00000 P5-A | P5-B
  B waits for A (pg_blocking_pids)
  A 00000 
  B 00000 P5-A | P5-B
  B 00000 13 | 23
  PASS

locked | READ COMMITTED
  A 00000 t
  B waits for A (pg_blocking_pids)
  A 00000 
  B 00000 f
  B 00000 
  A 00000 1
  PASS

exclude | READ COMMITTED
  A 00000 
  B waits for A (pg_blocking_pids)
  A 00000 
ERROR:  23P01: conflicting key value violates exclusion constraint "booking_no_overlap"
DETAIL:  Key (room_id, tstzrange(start_at, end_at, '[)'::text))=(4, ["2032-03-02 10:30:00+00","2032-03-02 11:30:00+00")) conflicts with existing key (room_id, tstzrange(start_at, end_at, '[)'::text))=(4, ["2032-03-02 10:00:00+00","2032-03-02 11:00:00+00")).
SCHEMA NAME:  public
TABLE NAME:  booking
CONSTRAINT NAME:  booking_no_overlap
LOCATION:  check_exclusion_or_unique_constraint, execIndexing.c:896
  B 23P01 
  B 00000 
  A 00000 1
  PASS

17/17 PASS
```
