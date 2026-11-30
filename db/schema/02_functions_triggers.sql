SET search_path = khudashov_food, exts, public;

CREATE OR REPLACE FUNCTION check_payment_amount()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE v_total numeric(14,2);
BEGIN
    SELECT total_amount INTO v_total FROM "order" WHERE order_id = NEW.order_id;
    IF v_total IS NULL THEN
        RAISE EXCEPTION 'Заказ % не существует', NEW.order_id;
    END IF;
    IF NEW.amount <> v_total THEN
        RAISE EXCEPTION 'Сумма платежа % должна равняться сумме заказа %', NEW.amount, v_total;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_payment_amount
BEFORE INSERT OR UPDATE OF order_id, amount ON payment
FOR EACH ROW EXECUTE FUNCTION check_payment_amount();

CREATE OR REPLACE FUNCTION sync_order_pay_status()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE v_order_id uuid;
DECLARE v_status order_pay_status;
BEGIN
    v_order_id := COALESCE(NEW.order_id, OLD.order_id);
    SELECT CASE
        WHEN bool_or(status = 'успех') THEN 'оплачен'::order_pay_status
        WHEN count(*) > 0 AND bool_and(status = 'ошибка') THEN 'ошибка'::order_pay_status
        ELSE 'ожидает'::order_pay_status
    END
    INTO v_status
    FROM payment WHERE order_id = v_order_id;

    UPDATE "order" SET pay_status = COALESCE(v_status, 'ожидает'::order_pay_status)
    WHERE order_id = v_order_id;
    IF TG_OP = 'UPDATE' AND OLD.order_id IS DISTINCT FROM NEW.order_id THEN
        SELECT CASE
            WHEN bool_or(status = 'успех') THEN 'оплачен'::order_pay_status
            WHEN count(*) > 0 AND bool_and(status = 'ошибка') THEN 'ошибка'::order_pay_status
            ELSE 'ожидает'::order_pay_status
        END INTO v_status FROM payment WHERE order_id = OLD.order_id;
        UPDATE "order" SET pay_status = COALESCE(v_status, 'ожидает'::order_pay_status)
        WHERE order_id = OLD.order_id;
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_sync_order_pay_status
AFTER INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW EXECUTE FUNCTION sync_order_pay_status();

CREATE OR REPLACE FUNCTION assert_exactly_one_success_payment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE v_order_id uuid;
DECLARE v_count integer;
BEGIN
    v_order_id := COALESCE(NEW.order_id, OLD.order_id);
    IF EXISTS (SELECT 1 FROM "order" WHERE order_id = v_order_id) THEN
        SELECT count(*) INTO v_count
        FROM payment WHERE order_id = v_order_id AND status = 'успех';
        IF v_count <> 1 THEN
            RAISE EXCEPTION 'Для заказа % должна существовать ровно одна успешная оплата (найдено %)', v_order_id, v_count;
        END IF;
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER ctr_payment_exactly_one_success
AFTER INSERT OR UPDATE OR DELETE ON payment
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION assert_exactly_one_success_payment();
CREATE CONSTRAINT TRIGGER ctr_order_exactly_one_success
AFTER INSERT ON "order"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION assert_exactly_one_success_payment();

CREATE OR REPLACE FUNCTION assert_order_has_position()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE v_order_id uuid;
BEGIN
    v_order_id := COALESCE(NEW.order_id, OLD.order_id);
    IF EXISTS (SELECT 1 FROM "order" WHERE order_id = v_order_id)
       AND NOT EXISTS (SELECT 1 FROM order_structure WHERE order_id = v_order_id) THEN
        RAISE EXCEPTION 'Заказ % должен содержать хотя бы одну позицию', v_order_id;
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER ctr_order_has_position_order
AFTER INSERT ON "order" DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION assert_order_has_position();
CREATE CONSTRAINT TRIGGER ctr_order_has_position_structure
AFTER INSERT OR UPDATE OR DELETE ON order_structure
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION assert_order_has_position();

CREATE OR REPLACE FUNCTION validate_review_target()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE v_restaurant uuid;
BEGIN
    SELECT restaurant_id INTO v_restaurant
    FROM "order" WHERE order_id = NEW.order_id AND client_id = NEW.client_id;
    IF v_restaurant IS NULL THEN
        RAISE EXCEPTION 'Заказ % не принадлежит клиенту %', NEW.order_id, NEW.client_id;
    END IF;

    IF NEW.entity_type = 'блюдо' THEN
        IF NOT EXISTS (
            SELECT 1 FROM order_structure
            WHERE order_id = NEW.order_id AND product_id = NEW.entity_id
        ) THEN
            RAISE EXCEPTION 'Блюдо % отсутствует в заказе %', NEW.entity_id, NEW.order_id;
        END IF;
    ELSIF NEW.entity_type = 'ресторан' THEN
        IF NEW.entity_id <> v_restaurant THEN
            RAISE EXCEPTION 'Ресторан отзыва не совпадает с рестораном заказа';
        END IF;
    ELSIF NEW.entity_type = 'заказ' THEN
        IF NEW.entity_id <> NEW.order_id THEN
            RAISE EXCEPTION 'Для отзыва на заказ entity_id должен совпадать с order_id';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_validate_review_target
BEFORE INSERT OR UPDATE OF client_id, order_id, entity_id, entity_type ON review
FOR EACH ROW EXECUTE FUNCTION validate_review_target();

CREATE OR REPLACE FUNCTION rating_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE
    v_old_type review_entity_type;
    v_old_id uuid;
    v_new_type review_entity_type;
    v_new_id uuid;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        v_old_type := OLD.entity_type;
        v_old_id := OLD.entity_id;
    END IF;
    IF TG_OP <> 'DELETE' THEN
        v_new_type := NEW.entity_type;
        v_new_id := NEW.entity_id;
    END IF;

    IF v_old_type = 'блюдо' AND
       (v_new_type IS DISTINCT FROM v_old_type OR v_new_id IS DISTINCT FROM v_old_id OR TG_OP = 'DELETE') THEN
        UPDATE product SET rating = (
            SELECT avg(rating)::numeric(3,2) FROM review
            WHERE entity_type = 'блюдо' AND entity_id = v_old_id
        ) WHERE product_id = v_old_id;
    ELSIF v_old_type = 'ресторан' AND
       (v_new_type IS DISTINCT FROM v_old_type OR v_new_id IS DISTINCT FROM v_old_id OR TG_OP = 'DELETE') THEN
        UPDATE restaurant SET rating = (
            SELECT avg(rating)::numeric(3,2) FROM review
            WHERE entity_type = 'ресторан' AND entity_id = v_old_id
        ) WHERE restaurant_id = v_old_id;
    END IF;

    IF v_new_type = 'блюдо' THEN
        UPDATE product SET rating = (
            SELECT avg(rating)::numeric(3,2) FROM review
            WHERE entity_type = 'блюдо' AND entity_id = v_new_id
        ) WHERE product_id = v_new_id;
    ELSIF v_new_type = 'ресторан' THEN
        UPDATE restaurant SET rating = (
            SELECT avg(rating)::numeric(3,2) FROM review
            WHERE entity_type = 'ресторан' AND entity_id = v_new_id
        ) WHERE restaurant_id = v_new_id;
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_rating_change
AFTER INSERT OR UPDATE OR DELETE ON review
FOR EACH ROW EXECUTE FUNCTION rating_change();

CREATE PROCEDURE add_product(
    p_restaurant_id uuid,
    p_product_category_id uuid,
    p_name varchar(120),
    p_price numeric(12,2),
    p_rating numeric(3,2),
    p_status product_status,
    p_description text,
    p_photo_url text DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM restaurant WHERE restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'Ресторан % не найден', p_restaurant_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM product_category WHERE product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'Категория % не найдена', p_product_category_id;
    END IF;
    INSERT INTO product(product_id, restaurant_id, product_category_id, product_name, price, rating, status, description, photo_url)
    VALUES (exts.uuid_generate_v4(), p_restaurant_id, p_product_category_id, p_name, p_price, p_rating, p_status, p_description, p_photo_url);
END;
$$;

CREATE OR REPLACE FUNCTION get_statistic()
RETURNS TABLE (
    restaurant_name varchar,
    best_product_name varchar,
    total_amount numeric,
    avg_amount numeric,
    best_user varchar
)
LANGUAGE sql STABLE AS $$
WITH delivered AS (
    SELECT o.order_id, o.restaurant_id, o.client_id, o.total_amount
    FROM "order" o
    WHERE o.status = 'доставлен'
),
restaurant_totals AS (
    SELECT d.restaurant_id, sum(d.total_amount) AS total_amount, avg(d.total_amount) AS avg_amount
    FROM delivered d GROUP BY d.restaurant_id
),
product_totals AS (
    SELECT d.restaurant_id, os.product_id, sum(os.quantity) AS qty
    FROM delivered d JOIN order_structure os USING(order_id)
    GROUP BY d.restaurant_id, os.product_id
),
best_products AS (
    SELECT DISTINCT ON (pt.restaurant_id)
           pt.restaurant_id, p.product_name
    FROM product_totals pt JOIN product p USING(product_id)
    ORDER BY pt.restaurant_id, pt.qty DESC, random()
),
user_totals AS (
    SELECT d.restaurant_id, d.client_id, count(*) AS orders_count
    FROM delivered d GROUP BY d.restaurant_id, d.client_id
),
best_users AS (
    SELECT DISTINCT ON (ut.restaurant_id)
           ut.restaurant_id, c.login
    FROM user_totals ut JOIN client c USING(client_id)
    ORDER BY ut.restaurant_id, ut.orders_count DESC, random()
)
SELECT r.restaurant_name,
       bp.product_name,
       COALESCE(rt.total_amount, 0)::numeric,
       COALESCE(rt.avg_amount, 0)::numeric,
       bu.login
FROM restaurant r
LEFT JOIN restaurant_totals rt USING(restaurant_id)
LEFT JOIN best_products bp USING(restaurant_id)
LEFT JOIN best_users bu USING(restaurant_id)
ORDER BY r.restaurant_name;
$$;

CREATE OR REPLACE PROCEDURE courier_salary()
LANGUAGE plpgsql
SET search_path = khudashov_food, exts, public
AS $$
DECLARE
    v_year integer := extract(year FROM localtimestamp)::integer;
    v_month integer := extract(month FROM localtimestamp)::integer;
BEGIN
    INSERT INTO courier_pay(year, month, courier_id, amount, coefficient_used)
    SELECT v_year, v_month, c.courier_id,
           round(c.coefficient * COALESCE(sum(o.commission), 0), 2),
           c.coefficient
    FROM courier c
    LEFT JOIN "order" o
      ON o.courier_id = c.courier_id
     AND o.status = 'доставлен'
     AND date_trunc('month', o.order_timestamp) = date_trunc('month', localtimestamp)
    GROUP BY c.courier_id, c.coefficient
    ON CONFLICT (year, month, courier_id) DO UPDATE
       SET amount = EXCLUDED.amount,
           coefficient_used = EXCLUDED.coefficient_used;

    UPDATE courier c
       SET coefficient = CASE
           WHEN x.deliveries <= 150 THEN 0.1
           WHEN x.deliveries <= 250 THEN 0.2
           WHEN x.deliveries <= 500 THEN 0.3
           ELSE 0.5
       END
    FROM (
        SELECT c2.courier_id, count(o.order_id) AS deliveries
        FROM courier c2
        LEFT JOIN "order" o
          ON o.courier_id = c2.courier_id
         AND o.status = 'доставлен'
         AND date_trunc('month', o.order_timestamp) = date_trunc('month', localtimestamp)
        WHERE c2.status <> 'уволен'
        GROUP BY c2.courier_id
    ) x
    WHERE c.courier_id = x.courier_id AND c.status <> 'уволен';
END;
$$;

CREATE OR REPLACE VIEW how_much_money AS
WITH RECURSIVE bounds AS (
    SELECT date_trunc('month', min(order_timestamp))::date AS first_month,
           date_trunc('month', max(order_timestamp))::date AS last_month
    FROM "order" WHERE status = 'доставлен'
),
months(month_start, last_month) AS (
    SELECT first_month, last_month FROM bounds WHERE first_month IS NOT NULL
    UNION ALL
    SELECT (month_start + interval '1 month')::date, last_month
    FROM months WHERE month_start < last_month
),
monthly_orders AS (
    SELECT date_trunc('month', order_timestamp)::date AS month_start,
           sum(order_amount)::numeric AS sum_no_commission,
           sum(total_amount)::numeric AS sum_with_commission
    FROM "order" WHERE status = 'доставлен'
    GROUP BY date_trunc('month', order_timestamp)::date
),
monthly_pay AS (
    SELECT make_date(year, month, 1) AS month_start, sum(amount)::numeric AS courier_pay
    FROM courier_pay GROUP BY year, month
),
base AS (
    SELECT m.month_start,
           COALESCE(mo.sum_no_commission, 0)::numeric AS sum_no_commission,
           COALESCE(mo.sum_with_commission, 0)::numeric AS sum_with_commission,
           (COALESCE(mo.sum_with_commission, 0) - COALESCE(mo.sum_no_commission, 0))::numeric AS commission,
           COALESCE(mp.courier_pay, 0)::numeric AS courier_pay
    FROM months m
    LEFT JOIN monthly_orders mo USING(month_start)
    LEFT JOIN monthly_pay mp USING(month_start)
),
lagged AS (
    SELECT *, lag(commission) OVER (ORDER BY month_start) AS prev_commission
    FROM base
)
SELECT to_char(month_start, 'YYYY-MM')::text AS year_month,
       sum_no_commission,
       sum_with_commission,
       commission,
       prev_commission,
       (commission - prev_commission)::numeric AS commission_diff,
       courier_pay,
       (commission - courier_pay)::numeric AS net_profit
FROM lagged
ORDER BY month_start;
$$;
