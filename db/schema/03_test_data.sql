CREATE OR REPLACE PROCEDURE insert_test_data(value integer)
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE
    v_i integer;
    v_j integer;
    v_client uuid;
    v_courier uuid;
    v_restaurant uuid;
    v_product uuid;
    v_category uuid;
    v_address uuid;
    v_order uuid;
    v_order_time timestamp;
    v_rating numeric(2,1);
    v_month date;
    v_coeff numeric(2,1);
    v_next_coeff numeric(2,1);
    v_deliveries integer;
    v_commission numeric(14,2);
    v_couriers uuid[];
    v_clients uuid[];
    v_restaurants uuid[];
    v_categories uuid[];
    v_addresses uuid[];
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'Параметр value должен быть положительным целым числом';
    END IF;

    FOR v_i IN 1..value LOOP
        INSERT INTO client(login, password, phone_number)
        VALUES (
            'client_' || exts.uuid_generate_v4()::text,
            md5(random()::text),
            '+7' || lpad((floor(random()*10000000000))::bigint::text, 10, '0')
        ) RETURNING client_id INTO v_client;
        v_clients := array_append(v_clients, v_client);

        INSERT INTO courier(fio, phone_number, status, hire_date, coefficient)
        VALUES (
            'Курьер ' || v_i || ' ' || substr(exts.uuid_generate_v4()::text,1,8),
            '+7' || lpad((floor(random()*10000000000))::bigint::text, 10, '0'),
            (enum_range(NULL::courier_status))[1],
            current_date - (floor(random()*180)::int),
            0.1
        ) RETURNING courier_id INTO v_courier;
        v_couriers := array_append(v_couriers, v_courier);

        INSERT INTO product_category(product_category_name)
        VALUES ('Категория ' || v_i || ' ' || substr(exts.uuid_generate_v4()::text,1,8))
        RETURNING product_category_id INTO v_category;
        v_categories := array_append(v_categories, v_category);
    END LOOP;

    FOR v_i IN 1..value LOOP
        INSERT INTO address(street, house_number, apartment_office)
        VALUES ('Улица ' || v_i, (1 + floor(random()*200))::int::text, NULL)
        RETURNING address_id INTO v_address;

        INSERT INTO restaurant(restaurant_name, address_id, description, work_start, work_end,
                               company_details, status)
        VALUES ('Ресторан ' || v_i || ' ' || substr(exts.uuid_generate_v4()::text,1,8),
                v_address, 'Тестовое описание ресторана', time '09:00', time '23:00',
                'Тестовые юридические реквизиты ' || v_i,
                (enum_range(NULL::restaurant_status))[1])
        RETURNING restaurant_id INTO v_restaurant;
        v_restaurants := array_append(v_restaurants, v_restaurant);
    END LOOP;

    FOR v_i IN 1..(value*4) LOOP
        INSERT INTO address(street, house_number, apartment_office)
        VALUES ('Проспект ' || v_i, (1 + floor(random()*200))::int::text,
                CASE WHEN random() < 0.5 THEN NULL ELSE (1 + floor(random()*300))::int::text END)
        RETURNING address_id INTO v_address;
        v_addresses := array_append(v_addresses, v_address);
        v_client := v_clients[1 + ((v_i-1) % value)];
        INSERT INTO client_address(client_id, address_id) VALUES (v_client, v_address);
    END LOOP;

    FOR v_i IN 1..(value*5) LOOP
        v_restaurant := v_restaurants[1 + ((v_i-1) % value)];
        v_category := v_categories[1 + ((v_i-1) % value)];
        INSERT INTO product(product_name, product_category_id, price, restaurant_id, photo_url, rating, status, description)
        VALUES ('Блюдо ' || v_i || ' ' || substr(exts.uuid_generate_v4()::text,1,8),
                v_category, 1500.00, v_restaurant, NULL, NULL,
                (enum_range(NULL::product_status))[1], 'Тестовое описание блюда');
    END LOOP;

    FOR v_i IN 1..(value*5) LOOP
        v_client := v_clients[1 + floor(random()*value)::int];
        v_courier := v_couriers[1 + floor(random()*value)::int];
        v_restaurant := v_restaurants[1 + floor(random()*value)::int];

        SELECT product_id INTO v_product
        FROM product WHERE restaurant_id = v_restaurant
        ORDER BY random() LIMIT 1;

        SELECT address_id INTO v_address
        FROM client_address WHERE client_id = v_client
        ORDER BY random() LIMIT 1;

        v_order_time := localtimestamp - interval '1 hour'
                                      - (floor(random()*179)::int || ' days')::interval
                                      - (floor(random()*86400)::int || ' seconds')::interval;

        INSERT INTO "order"(courier_id, client_id, address_id, restaurant_id,
                            order_timestamp, delivery_timestamp, order_amount,
                            status, pay_status, description)
        VALUES (v_courier, v_client, v_address, v_restaurant,
                v_order_time, v_order_time + interval '30 minutes', 1500.00,
                (enum_range(NULL::order_status))[4],
                (enum_range(NULL::order_pay_status))[2],
                'Тестовый заказ')
        RETURNING order_id INTO v_order;

        INSERT INTO order_structure(order_id, product_id, restaurant_id, quantity)
        VALUES (v_order, v_product, v_restaurant, 1.000);

        INSERT INTO payment(order_id, payment_type, amount, transaction_id,
                            transaction_timestamp, status)
        VALUES (v_order, (enum_range(NULL::payment_type))[1], 1650.00,
                exts.uuid_generate_v4(),
                v_order_time + interval '1 minute',
                (enum_range(NULL::payment_status))[1]);

        v_rating := (1 + floor(random()*5))::numeric(2,1);
        INSERT INTO review(client_id, review_timestamp, entity_id, entity_type,
                           order_id, description, photo_url, rating)
        VALUES (v_client, v_order_time + interval '1 hour', v_product,
                (enum_range(NULL::review_entity_type))[1], v_order,
                'Тестовый отзыв', NULL, v_rating);
    END LOOP;

    FOR v_i IN 1..value LOOP
        v_courier := v_couriers[v_i];
        FOR v_j IN 0..5 LOOP
            v_month := (date_trunc('month', current_date) - (v_j || ' months')::interval)::date;
            SELECT count(*) INTO v_deliveries
            FROM "order"
            WHERE courier_id = v_courier AND status = 'доставлен'
              AND order_timestamp >= (v_month - interval '1 month')
              AND order_timestamp < v_month;

            v_coeff := CASE
                WHEN v_deliveries <= 150 THEN 0.1
                WHEN v_deliveries <= 250 THEN 0.2
                WHEN v_deliveries <= 500 THEN 0.3
                ELSE 0.5
            END;

            SELECT COALESCE(sum(commission),0) INTO v_commission
            FROM "order"
            WHERE courier_id = v_courier AND status = 'доставлен'
              AND order_timestamp >= v_month
              AND order_timestamp < v_month + interval '1 month';

            INSERT INTO courier_pay(year, month, courier_id, amount, coefficient_used)
            VALUES (extract(year FROM v_month)::int, extract(month FROM v_month)::int,
                    v_courier, round(v_coeff * v_commission,2), v_coeff)
            ON CONFLICT (year, month, courier_id) DO UPDATE
                SET amount = EXCLUDED.amount,
                    coefficient_used = EXCLUDED.coefficient_used;
        END LOOP;

        SELECT count(*) INTO v_deliveries
        FROM "order"
        WHERE courier_id = v_courier AND status = 'доставлен'
          AND order_timestamp >= date_trunc('month', current_date)
          AND order_timestamp < date_trunc('month', current_date) + interval '1 month';

        v_next_coeff := CASE
            WHEN v_deliveries <= 150 THEN 0.1
            WHEN v_deliveries <= 250 THEN 0.2
            WHEN v_deliveries <= 500 THEN 0.3
            ELSE 0.5
        END;
        UPDATE courier SET coefficient = v_next_coeff WHERE courier_id = v_courier;
    END LOOP;
END;
$$;

CREATE OR REPLACE PROCEDURE erase_test_data()
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
BEGIN
    DELETE FROM review;
    DELETE FROM payment;
    DELETE FROM order_structure;
    DELETE FROM "order";
    DELETE FROM courier_pay;
    DELETE FROM product;
    DELETE FROM restaurant;
    DELETE FROM client_address;
    DELETE FROM address;
    DELETE FROM client;
    DELETE FROM courier;
    DELETE FROM product_category;
END;
$$;
