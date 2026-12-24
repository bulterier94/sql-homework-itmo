# Коворкинг · Практики 5 и 6

[Практика 5. Конкурентный доступ](docs/concurrency.md) · [Практика 6. Оптимизация](docs/optimization.md) · [Протоколы и планы](docs/results/)

## Запуск

Включи Docker Desktop и открой Git Bash в папке с `docker-compose.yml`. Нужны Docker Compose и Python 3.10+. Используется отдельный проект `coworking56` со своим томом. При первом запуске PostgreSQL 16 применяет `init.sql` и `schema.sql`.

```bash
docker compose up -d --wait
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U app -d coworking -f /labs/01_seed.sql
```

[Adminer](http://localhost:8082) · PostgreSQL · сервер `db` · пользователь и пароль `app` · база `coworking`. Для подключения с компьютера используется `127.0.0.1:5433`. Порты и пароль можно изменить в `.env` по примеру `.env.example`. Для `booking.py` в этом случае задай строку подключения через переменную окружения `DATABASE_URL`.

## Практика 5

```bash
python queries/05/run.py
docker compose logs db | grep -A 8 "deadlock detected"
```

Ожидаемый итог — `17/17 PASS`. Ошибки 40001, 40P01 и 23P01 предусмотрены сценариями. Для отдельной проверки сообщения о занятом времени выполните

```bash
python -m pip install -r requirements.txt
python booking.py
```

## Практика 6

```bash
docker compose exec -T db psql -X -U app -d coworking -f /labs/06/01_data.sql
docker compose exec -T db psql -X -U app -d coworking -f /labs/06/02_benchmark.sql > plans-local.txt
python queries/06/summary.py plans-local.txt
docker compose exec -T db psql -X -U app -d coworking -f /labs/06/03_partitions.sql > partitions-local.txt
```

Генератор оставляет в базе 120 000 броней P6. Индексы и временные разделы после измерений удаляются откатом. Для сравнения с исходным отчётом запускай практику 6 сразу после `01_seed.sql` на чистом томе. После практики 5 в базе будут дополнительные тестовые записи. Время и планы зависят от стенда.

Остановка с сохранением данных — `docker compose down`.

<details>
<summary>ER-диаграмма исходной схемы</summary>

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

`room_amenity` реализует связь M:N между помещениями и удобствами. `user_phone` — зависимая сущность с составным первичным ключом. `room.parent_room_id` задаёт иерархию помещений. У события `actor_user_id` может быть `NULL`, если действие выполнено системой. В `booking` тариф связан составным внешним ключом `(price_id, room_id)`, чтобы нельзя было выбрать тариф другой комнаты. Подробности о связях и ограничениях см. в [`docs/er.md`](docs/er.md).

</details>
