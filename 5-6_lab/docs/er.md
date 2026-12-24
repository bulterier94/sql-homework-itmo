# ER-диаграмма базы данных коворкинга

```mermaid
erDiagram
    APP_USER ||--o{ USER_PHONE : has
    APP_USER ||--o{ BOOKING : creates
    APP_USER o|--o{ BOOKING : changes
    APP_USER o|--o{ BOOKING_EVENT : performs
    ROOM o|--o{ ROOM : contains
    ROOM ||--o{ ROOM_PRICE : has_tariffs
    ROOM ||--o{ BOOKING : reserved_for
    ROOM ||--o{ ROOM_AMENITY : equipped_with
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
        int capacity
        bigint parent_room_id FK
        boolean is_active
    }
    ROOM_PRICE {
        bigint price_id PK
        bigint room_id FK
        numeric hourly_rate
        varchar currency
        timestamptz valid_from
        timestamptz valid_to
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

## Кардинальности и участие

| Связь | Кардинальность | Обязательность / смысл |
|---|---|---|
| `app_user` — `user_phone` | 1:N | Телефон принадлежит ровно одному пользователю; у пользователя может быть 0..N телефонов. `user_phone` — зависимая сущность. |
| `app_user` — `booking` | 1:N | Каждое бронирование принадлежит ровно одному пользователю; пользователь может не иметь бронирований. |
| `room` — `booking` | 1:N | Каждое бронирование относится к одной комнате; у комнаты может быть 0..N бронирований в разные периоды. |
| `room` — `room_price` | 1:N | Каждая запись тарифа принадлежит одной комнате; у комнаты есть история из одного или нескольких тарифов. |
| `room_price` — `booking` | 1:N | Каждое бронирование ссылается на один применённый тариф; один тариф может быть применён ко многим бронированиям. |
| `room` — `amenity` | M:N | Комната может иметь несколько удобств, а одно удобство может быть установлено во многих комнатах; связь реализована через `room_amenity`. |
| `room` — `room` | рекурсивная 1:N | У помещения может быть родительская зона/помещение; у родителя может быть несколько дочерних помещений. Циклы запрещены триггером. |
| `booking` — `booking_event` | 1:N | Событие относится ровно к одному бронированию; запись о создании появляется автоматически. |
| `app_user` — `booking_event` | 1:N, optional actor | Событие может быть связано с пользователем-инициатором; для системного события actor может быть `NULL`. |

## Ключи и атрибуты

- Суррогатные PK: `user_id`, `room_id`, `price_id`, `booking_id`, `amenity_id`, `event_id`.
- Альтернативные ключи: `lower(app_user.email)`, `room.room_code`, `booking.booking_code`, `amenity.amenity_code`; у `amenity.amenity_name` также уникальность.
- Составной PK: `(user_id, phone_number)` в `user_phone` и `(room_id, amenity_id)` в `room_amenity`.
- Многозначный атрибут пользователя — телефоны — вынесен в `user_phone`, а не хранится списком в одной колонке.
- Граница `valid_to` тарифа и `end_at` бронирования не включается в интервал. Поэтому два последовательных тарифа или бронирования могут соприкасаться на одной временной отметке.
