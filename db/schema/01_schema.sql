CREATE SCHEMA IF NOT EXISTS khudashov_food;
SET search_path = khudashov_food, exts, public;

CREATE TYPE restaurant_status AS ENUM ('активен', 'неактивен');
CREATE TYPE product_status AS ENUM ('доступно', 'нет_в_наличии', 'архив');
CREATE TYPE courier_status AS ENUM ('свободен', 'занят', 'на_доставке', 'уволен');
CREATE TYPE order_status AS ENUM ('создан', 'готовится', 'в_доставке', 'доставлен', 'отменён');
CREATE TYPE order_pay_status AS ENUM ('ожидает', 'оплачен', 'ошибка');
CREATE TYPE payment_status AS ENUM ('успех', 'ошибка', 'в_обработке');
CREATE TYPE payment_type AS ENUM ('карта', 'наличные', 'безнал');
CREATE TYPE review_entity_type AS ENUM ('блюдо', 'ресторан', 'заказ');

CREATE TABLE client (
    client_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    login varchar(80) NOT NULL UNIQUE,
    password varchar(32) NOT NULL,
    phone_number varchar(20) NOT NULL UNIQUE,
    CONSTRAINT ck_client_login_nonempty CHECK (length(login) BETWEEN 1 AND 80),
    CONSTRAINT ck_client_password_md5 CHECK (password ~ '^[0-9a-f]{32}$'),
    CONSTRAINT ck_client_phone_nonempty CHECK (length(phone_number) BETWEEN 1 AND 20)
);

CREATE TABLE address (
    address_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    street varchar(150) NOT NULL,
    house_number varchar(20) NOT NULL,
    apartment_office varchar(20),
    CONSTRAINT ck_address_street_nonempty CHECK (length(street) BETWEEN 1 AND 150),
    CONSTRAINT ck_address_house_nonempty CHECK (length(house_number) BETWEEN 1 AND 20),
    CONSTRAINT ck_address_apartment_nonempty CHECK (apartment_office IS NULL OR length(apartment_office) BETWEEN 1 AND 20)
);

CREATE TABLE client_address (
    client_id uuid NOT NULL,
    address_id uuid NOT NULL,
    CONSTRAINT pk_client_address PRIMARY KEY (client_id, address_id),
    CONSTRAINT fk_client_address_client FOREIGN KEY (client_id) REFERENCES client(client_id) ON DELETE RESTRICT,
    CONSTRAINT fk_client_address_address FOREIGN KEY (address_id) REFERENCES address(address_id) ON DELETE RESTRICT
);

CREATE TABLE restaurant (
    restaurant_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    restaurant_name varchar(120) NOT NULL,
    address_id uuid NOT NULL UNIQUE,
    description text NOT NULL,
    work_start time NOT NULL,
    work_end time NOT NULL,
    company_details text NOT NULL,
    rating numeric(3,2),
    status restaurant_status NOT NULL DEFAULT 'активен',
    CONSTRAINT fk_restaurant_address FOREIGN KEY (address_id) REFERENCES address(address_id) ON DELETE RESTRICT,
    CONSTRAINT ck_restaurant_name_nonempty CHECK (length(restaurant_name) BETWEEN 1 AND 120),
    CONSTRAINT ck_restaurant_work_hours CHECK (work_end > work_start),
    CONSTRAINT ck_restaurant_rating CHECK (rating IS NULL OR rating BETWEEN 0 AND 5),
    CONSTRAINT uq_restaurant_id_address UNIQUE (restaurant_id, address_id)
);

CREATE TABLE courier (
    courier_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    fio varchar(160) NOT NULL,
    phone_number varchar(20) NOT NULL,
    status courier_status NOT NULL DEFAULT 'свободен',
    hire_date date NOT NULL,
    dismissal_date date,
    coefficient numeric(2,1) NOT NULL DEFAULT 0.1,
    CONSTRAINT ck_courier_fio_nonempty CHECK (length(fio) BETWEEN 1 AND 160),
    CONSTRAINT ck_courier_phone_nonempty CHECK (length(phone_number) BETWEEN 1 AND 20),
    CONSTRAINT ck_courier_coefficient CHECK (coefficient BETWEEN 0.1 AND 0.5),
    CONSTRAINT ck_courier_dismissal CHECK (dismissal_date IS NULL OR dismissal_date >= hire_date),
    CONSTRAINT ck_courier_fired_has_date CHECK (status <> 'уволен' OR dismissal_date IS NOT NULL)
);

CREATE TABLE courier_pay (
    year integer NOT NULL,
    month integer NOT NULL,
    courier_id uuid NOT NULL,
    amount numeric(14,2) NOT NULL,
    coefficient_used numeric(2,1) NOT NULL,
    CONSTRAINT pk_courier_pay PRIMARY KEY (year, month, courier_id),
    CONSTRAINT fk_courier_pay_courier FOREIGN KEY (courier_id) REFERENCES courier(courier_id) ON DELETE RESTRICT,
    CONSTRAINT ck_courier_pay_year CHECK (year BETWEEN 2000 AND 9999),
    CONSTRAINT ck_courier_pay_month CHECK (month BETWEEN 1 AND 12),
    CONSTRAINT ck_courier_pay_amount CHECK (amount >= 0),
    CONSTRAINT ck_courier_pay_coefficient CHECK (coefficient_used BETWEEN 0.1 AND 0.5)
);

CREATE TABLE product_category (
    product_category_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_category_name varchar(80) NOT NULL,
    CONSTRAINT ck_product_category_name CHECK (length(product_category_name) BETWEEN 1 AND 80)
);

CREATE TABLE product (
    product_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_name varchar(120) NOT NULL,
    product_category_id uuid NOT NULL,
    price numeric(12,2) NOT NULL,
    restaurant_id uuid NOT NULL,
    photo_url text,
    rating numeric(3,2),
    status product_status NOT NULL DEFAULT 'доступно',
    description text NOT NULL,
    CONSTRAINT fk_product_category FOREIGN KEY (product_category_id) REFERENCES product_category(product_category_id) ON DELETE RESTRICT,
    CONSTRAINT fk_product_restaurant FOREIGN KEY (restaurant_id) REFERENCES restaurant(restaurant_id) ON DELETE RESTRICT,
    CONSTRAINT ck_product_name CHECK (length(product_name) BETWEEN 1 AND 120),
    CONSTRAINT ck_product_price CHECK (price >= 0),
    CONSTRAINT ck_product_rating CHECK (rating IS NULL OR rating BETWEEN 0 AND 5),
    CONSTRAINT uq_product_id_restaurant UNIQUE (product_id, restaurant_id)
);

CREATE TABLE "order" (
    order_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    courier_id uuid NOT NULL,
    client_id uuid NOT NULL,
    address_id uuid NOT NULL,
    restaurant_id uuid NOT NULL,
    order_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    delivery_timestamp timestamp,
    order_amount numeric(14,2) NOT NULL,
    commission numeric(14,2) GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED,
    total_amount numeric(14,2) GENERATED ALWAYS AS (order_amount + round(order_amount * 0.10, 2)) STORED,
    status order_status NOT NULL DEFAULT 'создан',
    pay_status order_pay_status NOT NULL DEFAULT 'ожидает',
    description text NOT NULL,
    CONSTRAINT fk_order_courier FOREIGN KEY (courier_id) REFERENCES courier(courier_id) ON DELETE RESTRICT,
    CONSTRAINT fk_order_client FOREIGN KEY (client_id) REFERENCES client(client_id) ON DELETE RESTRICT,
    CONSTRAINT fk_order_client_address FOREIGN KEY (client_id, address_id) REFERENCES client_address(client_id, address_id) ON DELETE RESTRICT,
    CONSTRAINT fk_order_restaurant FOREIGN KEY (restaurant_id) REFERENCES restaurant(restaurant_id) ON DELETE RESTRICT,
    CONSTRAINT ck_order_amount CHECK (order_amount > 0),
    CONSTRAINT ck_order_total_min CHECK (order_amount + round(order_amount * 0.10, 2) >= 1000),
    CONSTRAINT ck_order_delivery_time CHECK (delivery_timestamp IS NULL OR delivery_timestamp >= order_timestamp),
    CONSTRAINT ck_order_delivery_status CHECK ((status = 'доставлен' AND delivery_timestamp IS NOT NULL) OR (status <> 'доставлен' AND delivery_timestamp IS NULL)),
    CONSTRAINT uq_order_id_restaurant UNIQUE (order_id, restaurant_id),
    CONSTRAINT uq_order_id_client UNIQUE (order_id, client_id)
);

CREATE TABLE order_structure (
    order_id uuid NOT NULL,
    product_id uuid NOT NULL,
    restaurant_id uuid NOT NULL,
    quantity numeric(10,3) NOT NULL,
    CONSTRAINT pk_order_structure PRIMARY KEY (order_id, product_id),
    CONSTRAINT fk_order_structure_order_restaurant FOREIGN KEY (order_id, restaurant_id) REFERENCES "order"(order_id, restaurant_id) ON DELETE CASCADE,
    CONSTRAINT fk_order_structure_product_restaurant FOREIGN KEY (product_id, restaurant_id) REFERENCES product(product_id, restaurant_id) ON DELETE RESTRICT,
    CONSTRAINT ck_order_structure_quantity CHECK (quantity > 0)
);

CREATE TABLE payment (
    payment_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    order_id uuid NOT NULL,
    payment_type payment_type NOT NULL,
    amount numeric(14,2) NOT NULL,
    transaction_id uuid NOT NULL UNIQUE,
    transaction_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    status payment_status NOT NULL,
    CONSTRAINT fk_payment_order FOREIGN KEY (order_id) REFERENCES "order"(order_id) ON DELETE CASCADE,
    CONSTRAINT ck_payment_amount CHECK (amount > 0)
);

CREATE TABLE review (
    review_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    client_id uuid NOT NULL,
    review_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    entity_id uuid NOT NULL,
    entity_type review_entity_type NOT NULL,
    order_id uuid NOT NULL,
    description text NOT NULL,
    photo_url text,
    rating numeric(2,1) NOT NULL,
    CONSTRAINT fk_review_client FOREIGN KEY (client_id) REFERENCES client(client_id) ON DELETE RESTRICT,
    CONSTRAINT fk_review_order_client FOREIGN KEY (order_id, client_id) REFERENCES "order"(order_id, client_id) ON DELETE CASCADE,
    CONSTRAINT ck_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT uq_review_one_entity_per_order UNIQUE (order_id, entity_type, entity_id)
);
