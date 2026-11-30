# Обоснование ограничений

## Enum-типы

| Тип | Значения | BR |
|---|---|---|
| `restaurant_status` | `активен`, `неактивен` | BR-4.3 |
| `product_status` | `доступно`, `нет_в_наличии`, `архив` | BR-5.5 |
| `courier_status` | `свободен`, `занят`, `на_доставке`, `уволен` | BR-6.2 |
| `order_status` | `создан`, `готовится`, `в_доставке`, `доставлен`, `отменён` | BR-7.7 |
| `order_pay_status` | `ожидает`, `оплачен`, `ошибка` | BR-7.9 |
| `payment_status` | `успех`, `ошибка`, `в_обработке` | BR-8.2 |
| `payment_type` | `карта`, `наличные`, `безнал` | BR-8.2 |
| `review_entity_type` | `блюдо`, `ресторан`, `заказ` | BR-9.1 |

## Ловушки

### Ловушка 1: `payment` — неполная сущность

Добавлены `payment_type`, `amount`, `transaction_id`, `transaction_timestamp`, `status`, эти атрибуты обязательны по BR-8.2. Тип оплаты находится в `payment`, а не в `order`, потому что у одного заказа могут быть попытки с разными способами оплаты (BR-8.6). `transaction_id` уникален (BR-8.3). Частичный UNIQUE допускает не более одной успешной попытки на заказ; проверка отложенным constraint trigger должна дополнительно обеспечивать наличие ровно одной успешной попытки к моменту фиксации транзакции (BR-8.1). Сумма попытки сверяется с `order.total_amount` триггером (BR-8.4).

### Ловушка 2: `order.address_id` — принадлежность клиенту (BR-7.4)

Составной FK: `FOREIGN KEY (client_id, address_id) REFERENCES client_address(client_id, address_id)`. Он не позволяет оформить заказ на адрес, не привязанный к клиенту (BR-7.4).

### Ловушка 3: `order_structure` — один ресторан в заказе (BR-7.3)

В `order_structure` добавлен `restaurant_id`. Составной FK `(order_id, restaurant_id)` ссылается на `"order"(order_id, restaurant_id)`, а `(product_id, restaurant_id)` на `product(product_id, restaurant_id)`. Таким образом, позиция может ссылаться только на блюдо ресторана, указанного в заказе (BR-7.3). Значение `restaurant_id` не является независимым фактом и всегда проверяется двумя FK.

### Ловушка 4: `review` — полиморфизм (BR-9.1)

Сохранены контрактные поля `entity_type` и `entity_id`. Обычный FK на три разные таблицы невозможен, поэтому валидность `entity_id` и факт заказа блюда проверяются триггером: для `блюдо` оно должно присутствовать в `order_structure` этого заказа, для `ресторан` объект должен совпадать с рестораном заказа, для `заказ` `entity_id` должен совпадать с `order_id`. Клиент отзыва составным FK привязан к клиенту заказа (BR-9.2). Уникальность `(order_id, entity_type, entity_id)` обеспечивает не более одного отзыва на объект в заказе (BR-9.5).

## CHECK-ограничения

| Таблица | Столбец | Условие | BR | Обоснование |
|---|---|---|---|---|
| client | login | длина 1..80 | BR-2.1, BR-11.3 | Логин обязателен и не может быть пустой строкой |
| client | password | 32 hex-символа | BR-2.3 | Хранится MD5-хэш |
| client | phone_number | длина 1..20 | BR-2.1, BR-11.3 | Телефон обязателен и непустой |
| address | street | длина 1..150 | BR-3.1, BR-11.3 | Улица обязательна и непустая |
| address | house_number | длина 1..20 | BR-3.1, BR-11.3 | Номер дома обязателен и непустой |
| address | apartment_office | NULL или длина 1..20 | BR-3.2, BR-11.3 | Квартира может отсутствовать, но заданное значение не пустое |
| restaurant | restaurant_name | длина 1..120 | BR-4.1, BR-11.3 | Название обязательно и непустое |
| restaurant | work_start, work_end | `work_end > work_start` | BR-4.4 | Время закрытия позже открытия |
| restaurant | rating | NULL или 0..5 | BR-4.2 | Рейтинг в диапазоне от 0 до 5, NULL до появления отзывов (BR-9.7) |
| courier | fio | длина 1..160 | BR-6.1, BR-11.3 | ФИО курьера обязательно и непустое |
| courier | phone_number | длина 1..20 | BR-6.1, BR-11.3 | Телефон курьера обязателен и непустой |
| courier | coefficient | 0.1..0.5 | BR-6.4 | Коэффициент в допустимом диапазоне |
| courier | dismissal_date | NULL или `>= hire_date` | BR-6.1, BR-11.3 | Дата увольнения не раньше даты найма |
| courier | status, dismissal_date | уволен - дата не NULL | BR-6.3 | Уволенный курьер обязан иметь дату увольнения |
| courier_pay | year | 2000..9999 | BR-10.2 | Год выплаты хранится целым допустимым годом |
| courier_pay | month | 1..12 | BR-10.2 | Номер месяца календарный |
| courier_pay | amount | `>= 0` | BR-10.4 | Зарплата неотрицательна |
| courier_pay | coefficient_used | 0.1..0.5 | BR-6.4, BR-10.2 | Применённый коэффициент находится в диапазоне |
| product_category | product_category_name | длина 1..80 | BR-5.7, BR-11.3 | Название категории обязательно и непустое |
| product | product_name | длина 1..120 | BR-5.2, BR-11.3 | Название блюда обязательно и непустое |
| product | price | `>= 0` | BR-5.3 | Цена неотрицательна |
| product | rating | NULL или 0..5 | BR-5.4, BR-9.7 | Рейтинг в диапазоне, NULL при отсутствии отзывов |
| order | order_amount | `>= 1000` | BR-1.8, BR-7.11 | Минимальная сумма заказа |
| order | delivery_timestamp | NULL или `>= order_timestamp` | BR-7.13 | Доставка не может завершиться раньше создания |
| order | status, delivery_timestamp | доставлен - дата задана, иначе NULL | BR-7.12 | Время окончания заполнено только для доставленного заказа |
| order_structure | quantity | `> 0` | BR-7.15 | Количество позиции положительное |
| payment | amount | `> 0` | BR-8.2 | Сумма попытки оплаты положительная, равенство сумме заказа проверяет триггер (BR-8.4) |
| payment | transaction_id | длина 1..160 | BR-8.3, BR-11.3 | Внешний идентификатор обязателен и непустой |
| review | rating | 1..5 | BR-9.4 | Рейтинг отзыва от 1 до 5 |

## UNIQUE-ограничения

| Таблица | Столбцы | BR | Обоснование |
|---|---|---|---|
| client | login | BR-2.2 | Логин клиента уникален |
| client | phone_number | BR-2.2 | Телефон клиента уникален |
| client_address | (client_id, address_id) PK | BR-2.5 | Один адрес нельзя привязать одному клиенту дважды |
| restaurant | address_id | BR-3.3 | Два ресторана не могут делить физический адрес |
| restaurant | (restaurant_id, address_id) | BR-3.3 | Кандидатный ключ для составной ссылки на ресторан и адрес |
| product | (product_id, restaurant_id) | BR-5.1, BR-7.3 | Кандидатный ключ для проверки ресторана блюда в позиции заказа |
| order | (order_id, restaurant_id) | BR-7.2, BR-7.3 | Кандидатный ключ для проверки ресторана заказа в позиции |
| order | (order_id, client_id) | BR-9.2 | Кандидатный ключ для проверки, что автор отзыва является клиентом заказа |
| order_structure | (order_id, product_id) PK | BR-7.16 | Одно блюдо не повторяется в заказе |
| payment | transaction_id | BR-8.3 | Внешний идентификатор транзакции уникален |
| payment | уникальный частичный индекс `(order_id) WHERE status='успех'` | BR-8.1 | Не более одной успешной попытки оплаты на заказ, ровно одна дополнительно проверяется отложенным триггером |
| courier_pay | (year, month, courier_id) PK | BR-10.3 | Одна выплата курьеру за месяц |
| review | (order_id, entity_type, entity_id) | BR-9.5 | Не более одного отзыва на объект в рамках заказа |

## FK-ограничения

| Таблица | Столбцы | → Таблица | BR | Обоснование |
|---|---|---|---|---|
| client_address | client_id | client(client_id) | BR-2.4 | Связь адреса с существующим клиентом |
| client_address | address_id | address(address_id) | BR-2.4 | Связь клиента с существующим адресом |
| restaurant | address_id | address(address_id) | BR-3.3 | У ресторана существует адрес |
| courier_pay | courier_id | courier(courier_id) | BR-10.2 | Выплата относится к существующему курьеру |
| product | product_category_id | product_category(product_category_id) | BR-5.1 | Блюдо относится к существующей категории |
| product | restaurant_id | restaurant(restaurant_id) | BR-5.1 | Блюдо принадлежит существующему ресторану |
| order | courier_id | courier(courier_id) | BR-7.5 | Доставку выполняет существующий курьер |
| order | client_id | client(client_id) | BR-7.1 | Заказ оформляет существующий клиент |
| order | (client_id, address_id) | client_address(client_id, address_id) | BR-7.4 | Адрес доставки привязан к клиенту заказа |
| order | restaurant_id | restaurant(restaurant_id) | BR-7.2 | Заказ относится к существующему ресторану |
| order_structure | (order_id, restaurant_id) | order(order_id, restaurant_id) | BR-7.14 | Позиция принадлежит существующему заказу и тому же ресторану |
| order_structure | (product_id, restaurant_id) | product(product_id, restaurant_id) | BR-7.3 | Блюдо позиции принадлежит ресторану заказа |
| payment | order_id | order(order_id) | BR-8.1 | Попытка оплаты относится к существующему заказу |
| review | client_id | client(client_id) | BR-9.2 | Автор отзыва - существующий клиент |
| review | (order_id, client_id) | order(order_id, client_id) | BR-9.2 | Отзыв относится к заказу именно этого клиента |

## NOT NULL (только бизнес-обязательные)

| Таблица | Столбец | BR | Обоснование |
|---|---|---|---|
| restaurant | description, company_details | BR-4.1, BR-4.5 | Описание и юридические реквизиты входят в состав данных ресторана |
| courier | hire_date | BR-6.1 | Дата найма входит в обязательные сведения курьера |
| product | description | BR-5.2 | Описание входит в состав данных блюда |
| order | description | BR-7.6 | В ERD атрибут заказа предусмотрен, обязательность трактуется по общему BR-11.3 |
| review | description | BR-9.3 | Текст отзыва обязателен |

## NULL (осознанно разрешено)

| Таблица | Столбец | BR | Почему NULL |
|---|---|---|---|
| address | apartment_office | BR-3.2 | Для частного дома или отдельного входа квартира или офис не указываются |
| product | photo_url | BR-5.6 | Фотография блюда необязательна |
| courier | dismissal_date | BR-6.3 | У работающего курьера дата увольнения отсутствует |
| order | delivery_timestamp | BR-7.12 | До завершения доставки время окончания отсутствует |
| review | photo_url | BR-9.3 | Фотография отзыва необязательна |
| restaurant, product | rating | BR-9.7 | При отсутствии отзывов агрегированный рейтинг равен NULL |

## DEFAULT и GENERATED

| Таблица | Столбец | Что | Обоснование |
|---|---|---|---|
| все таблицы с UUID PK | *_id | `DEFAULT exts.uuid_generate_v4()` | BR-11.1 требует серверную генерацию UUID |
| courier | coefficient | `DEFAULT 0.1` | Изначальный коэффициент нового курьера (BR-6.5) |
| order | order_timestamp | `DEFAULT localtimestamp` | Время создания фиксируется сервером (BR-7.1, BR-11.2) |
| order | commission | `GENERATED ALWAYS AS round(order_amount * 0.10, 2)` | Фиксированные 10% от стоимости блюд (BR-1.4, BR-7.10) |
| order | total_amount | `GENERATED ALWAYS AS order_amount + round(order_amount * 0.10, 2)` | Общая сумма равна стоимости блюд плюс комиссия (BR-7.10) |
| payment | transaction_timestamp | `DEFAULT localtimestamp` | Дата и время транзакции фиксируется сервером (BR-8.2, BR-11.2) |
| review | review_timestamp | `DEFAULT localtimestamp` | Дата отзыва фиксируется сервером (BR-9.3, BR-11.2) |

## Нормализация (3НФ)

Атомарные атрибуты вынесены в отдельные сущности: адреса, категории, клиенты, рестораны, курьеры, заказы, платежи, позиции, отзывы и выплаты. Связи M:N представлены таблицами `client_address` и `order_structure`. Неключевые атрибуты зависят от ключа своей таблицы; транзитивные зависимости между сущностями не хранятся.

`commission` и `total_amount` вычисляются из `order_amount` и не вводятся как независимо редактируемые данные. `product.rating` и `restaurant.rating` являются агрегатами отзывов; их хранение это осознанная денормализация для чтения, поддерживаемая триггером `rating_change()` (BR-9.6-9.7). `review.entity_type + entity_id` - полиморфная ссылка, валидность которой обеспечивает триггер, поскольку один FK не может ссылаться на три таблицы.

В `order_structure` добавлен `restaurant_id` как атрибут для декларативной проверки правила BR-7.3 составными FK. Он функционально определяется заказом и не вводится как самостоятельный бизнес-факт.
