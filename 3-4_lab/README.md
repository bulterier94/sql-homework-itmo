## Модель данных

| Таблица | Назначение |
|---|---|
| `app_user` | Пользователи и сотрудники |
| `room` | Помещения и иерархия зон |
| `room_price` | История почасовых тарифов |
| `booking` | Бронирования и зафиксированная цена |
| `amenity` | Справочник удобств |
| `room_amenity` | Связь помещений и удобств (M:N) |
| `user_phone` | Телефоны пользователя |
| `booking_event` | История изменений бронирования |

### ER-диаграмма

```mermaid
erDiagram
    APP_USER ||--o{ USER_PHONE : has
    APP_USER ||--o{ BOOKING : creates
    APP_USER o|--o{ BOOKING : changes
    APP_USER o|--o{ BOOKING_EVENT : acts_in
    ROOM o|--o{ ROOM : parent_of
    ROOM ||--o{ ROOM_PRICE : has_tariffs
    ROOM ||--o{ BOOKING : reserved_for
    ROOM ||--o{ ROOM_AMENITY : has
    AMENITY ||--o{ ROOM_AMENITY : assigned_to
    ROOM_PRICE ||--o{ BOOKING : selected_for
    BOOKING ||--|{ BOOKING_EVENT : records

    APP_USER {
        bigint user_id PK
        varchar email UK
        varchar full_name
        timestamptz created_at
    }
    USER_PHONE {
        bigint user_id PK, FK
        varchar phone_number PK
        varchar phone_label
        timestamptz created_at
    }
    ROOM {
        bigint room_id PK
        varchar room_code UK
        varchar room_name
        varchar space_type
        integer capacity
        bigint parent_room_id FK
        boolean is_active
        timestamptz created_at
    }
    ROOM_PRICE {
        bigint price_id PK
        bigint room_id FK
        numeric hourly_rate
        varchar currency
        timestamptz valid_from
        timestamptz valid_to
        timestamptz created_at
    }
    BOOKING {
        bigint booking_id PK
        varchar booking_code UK
        bigint user_id FK
        bigint room_id FK
        bigint price_id FK
        timestamptz start_at
        timestamptz end_at
        numeric hourly_rate_at_booking
        varchar currency_at_booking
        varchar status
        bigint changed_by_user_id FK
        text notes
        timestamptz created_at
    }
    AMENITY {
        bigint amenity_id PK
        varchar amenity_code UK
        varchar amenity_name UK
    }
    ROOM_AMENITY {
        bigint room_id PK, FK
        bigint amenity_id PK, FK
        timestamptz assigned_at
    }
    BOOKING_EVENT {
        bigint event_id PK
        bigint booking_id FK
        bigint actor_user_id FK
        varchar event_type
        timestamptz event_time
        jsonb details
    }
```

`room_amenity` реализует связь M:N между помещениями и удобствами. `user_phone` — зависимая сущность с составным первичным ключом. `room.parent_room_id` задаёт иерархию помещений; у события `actor_user_id` может быть `NULL`, если действие выполнено системой. В `booking` тариф связан составным внешним ключом `(price_id, room_id)`, чтобы нельзя было выбрать тариф другой комнаты. Подробности кардинальностей и ограничений: [`docs/er.md`](docs/er.md).

## История стоимости

Тарифы хранятся отдельно в `room_price`: для каждой комнаты задаются цена и период действия `[valid_from, valid_to)`. Пересекающиеся периоды запрещены. `valid_to = NULL` означает, что дата окончания не задана.

При создании бронирования система сохраняет применённый тариф и снимок цены в `booking`. Последующее изменение тарифа не меняет стоимость уже оформленного бронирования. Для изменения цены предусмотрена функция `change_room_price()`; пример — `queries/04_change_room_price.sql`.

## SQL vs NoSQL

**Сценарий:** хранение истории создания, переноса и смены статуса бронирования.

В PostgreSQL события хранятся отдельными строками в `booking_event`, связанными с `booking` внешним ключом. Историю одного бронирования можно получить так:

```sql
SELECT event_type, event_time, details
FROM booking_event
WHERE booking_id = 1
ORDER BY event_time, event_id;
```

Для отчётов по пользователям и помещениям используются `JOIN` и `GROUP BY`. Транзакции нужны, чтобы изменение бронирования и запись события сохранялись атомарно.

В документной модели события можно хранить вложенным массивом в документе бронирования:

```json
{
  "booking_id": 1,
  "status": "confirmed",
  "events": [
    {"type": "created", "time": "2026-12-01T10:00:00Z"},
    {"type": "confirmed", "time": "2026-12-01T10:15:00Z"}
  ]
}
```

Для чтения истории одного бронирования `JOIN` не нужен. Но отчёты по нескольким сущностям потребуют агрегирования или дублирования данных; междокументные связи и часть проверок целостности придётся обеспечивать приложению.

**Вывод:** для коворкинга подходит PostgreSQL: здесь много связанных сущностей, важны внешние ключи, транзакции, отсутствие пересекающихся бронирований и сохранение цены. Документная модель удобна для гибких документов, но не даёт достаточного преимущества для основной системы. Дополнительные сведения о событиях при этом можно хранить в `JSONB`.

## Запуск

Требуется запущенный Docker Desktop. В корне проекта выполните:

```bash
cp .env.example .env
docker compose up -d
docker compose ps
```

При первом запуске на пустом volume автоматически выполняются `init.sql` и затем `schema.sql`. Повторный запуск контейнеров не запускает init-скрипты заново.

Подключение через `psql`:

```bash
docker compose exec db psql -U app -d coworking
```

Adminer: <http://localhost:8081> — система PostgreSQL, сервер `db`, пользователь `app`, пароль `app`, база `coworking` (или значения из `.env`).

## Проверка

Загрузить демонстрационные данные и выполнить тесты:

```bash
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U app -d coworking < queries/01_seed.sql
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U app -d coworking < queries/02_constraints.sql
```

Для демонстрации изменения цены (выполнить один раз после загрузки данных):

```bash
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U app -d coworking < queries/04_change_room_price.sql
```

Проверить сохранённые данные, тарифы, бронирования, события и ограничения:

```bash
docker compose exec -T db psql -U app -d coworking < queries/05_verify_tests.sql
```

`05_verify_tests.sql` содержит отдельный read-only запрос для каждого проверяемого инварианта. Для V03–V14 и V16 пустой результат означает, что нарушений нет; V01–V02 выводят `PASS` и число нарушений. V15 и V17 показывают историю тарифов и события; V18 — ограничения и триггеры. `01_seed.sql` создаёт бронирование `DEMO-BOOKING-1`, чтобы содержимое бронирований и событий было видно сразу. Скрипт изменения цены запускается один раз: он создаёт тариф с 1 января 2027 года.

**Важно:** `02_constraints.sql` выполняет тесты в транзакции и заканчивает `ROLLBACK`, поэтому строки с кодами `TEST-*` после запуска не остаются в БД. Результат негативных тестов виден в сообщениях `PASS` при запуске `02_constraints.sql`; `05_verify_tests.sql` проверяет уже сохранённое состояние базы и наличие защищающих ограничений.

## Ключи и ограничения

- `user_id`, `room_id`, `booking_id` — суррогатные первичные ключи. Email пользователя и коды комнаты/бронирования имеют уникальность как альтернативные ключи.
- `room_amenity` использует составной PK `(room_id, amenity_id)` для связи M:N; `user_phone` — составной PK `(user_id, phone_number)` для номеров одного пользователя.
- Внешние ключи и `CHECK` защищают ссылки, обязательные данные и допустимые значения. `room_price_no_overlap` запрещает пересечение периодов тарифов, `booking_no_overlap` — пересечение активных бронирований.
- Суррогатный `user_id` не меняется при смене email. Если бы email был PK, пришлось бы обновлять все ссылающиеся внешние ключи и связанные индексы.
- Самые сложные ограничения — запрет пересечения временных интервалов тарифов и бронирований: обычного `UNIQUE` для этого недостаточно, поэтому используются exclusion constraints с GiST.
- Строго проверяются связи, статусы, интервалы и цены; гибкими остаются дополнительные данные событий в `JSONB`.


`POSTGRES_PORT` можно изменить в `.env`, если порт `5432` занят. Не используйте `docker compose down -v`, если нужно сохранить данные базы.
