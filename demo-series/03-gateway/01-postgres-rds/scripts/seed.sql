CREATE TABLE IF NOT EXISTS customers (
  id          INT PRIMARY KEY,
  name        TEXT NOT NULL,
  city        TEXT
);

CREATE TABLE IF NOT EXISTS products (
  id          INT PRIMARY KEY,
  name        TEXT NOT NULL,
  price_usd   NUMERIC(10,2),
  in_stock    BOOLEAN
);

CREATE TABLE IF NOT EXISTS orders (
  id          INT PRIMARY KEY,
  customer_id INT REFERENCES customers(id),
  product_id  INT REFERENCES products(id),
  quantity    INT,
  status      TEXT,
  ordered_on  DATE
);

INSERT INTO customers (id, name, city) VALUES
  (1, 'Ada Lovelace', 'London'),
  (2, 'Alan Turing', 'Manchester'),
  (3, 'Grace Hopper', 'New York')
ON CONFLICT (id) DO NOTHING;

INSERT INTO products (id, name, price_usd, in_stock) VALUES
  (42, 'Aurora Wireless Headphones', 129.00, true),
  (7,  'Nimbus Smart Speaker', 89.00, false),
  (13, 'Comet Mechanical Keyboard', 149.00, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO orders (id, customer_id, product_id, quantity, status, ordered_on) VALUES
  (1001, 1, 42, 1, 'Shipped',    '2026-05-01'),
  (1002, 2, 7,  2, 'Processing', '2026-05-03'),
  (1003, 3, 42, 1, 'Delivered',  '2026-05-04'),
  (1004, 1, 13, 3, 'Shipped',    '2026-05-10')
ON CONFLICT (id) DO NOTHING;
