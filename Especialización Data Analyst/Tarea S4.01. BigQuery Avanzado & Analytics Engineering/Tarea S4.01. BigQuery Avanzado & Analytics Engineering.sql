SELECT t.transaction_id, DATE(t.timestamp) AS transaction_date, c.country
FROM `sprint3-analytics-fede-martine.sprint3_silver.transactions_clean` AS t
JOIN `sprint3-analytics-fede-martine.sprint3_silver.companies_clean` AS c
ON t.business_id = c.company_id
WHERE (DATE(t.timestamp) = "2022-03-12") AND (c.country = "Germany");

CREATE OR REPLACE TABLE `sprint3-analytics-fede-martine.sprint3_silver.transactions_recent`
AS 
SELECT 
* EXCEPT(timestamp),
TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL CAST(RAND() * 50 AS INT64) DAY) AS timestamp
FROM `sprint3-analytics-fede-martine.sprint3_silver.transactions_clean`;

SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_silver.transactions_recent`

CREATE OR REPLACE TABLE `sprint3-analytics-fede-martine.sprint3_gold.fact_transactions_optimized`
PARTITION BY DATE(timestamp)
CLUSTER BY business_id
AS
SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_silver.transactions_recent`;

SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_silver.transactions_recent`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY);

SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_gold.fact_transactions_optimized`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY);

CREATE OR REPLACE MATERIALIZED VIEW `sprint3-analytics-fede-martine.sprint3_gold.mv_daily_sales`
AS
SELECT DATE(timestamp) AS fecha, SUM(amount) AS total_ventas 
FROM `sprint3-analytics-fede-martine.sprint3_gold.fact_transactions_optimized`
WHERE declined = 0
GROUP BY fecha;

SELECT fecha, ROUND(total_ventas, 2) AS total_ventas
FROM `sprint3-analytics-fede-martine.sprint3_gold.mv_daily_sales`
ORDER BY total_ventas DESC;

WITH VIP_Stats AS (
  SELECT 
  u.user_id,
  CONCAT(u.name, " ", u.surname) AS nombre_completo, 
  u.email,
  COUNT(t.transaction_id) AS num_compras,
  ROUND(AVG(t.amount),2) AS ticket_medio,
  MAX(t.amount) AS max_compra,
  ROUND(SUM(t.amount),2) AS total_gastado
  FROM `sprint3-analytics-fede-martine.sprint3_silver.users_combined` AS u
  LEFT JOIN `sprint3-analytics-fede-martine.sprint3_silver.transactions_clean` AS t
  ON u.user_id = t.user_id
  GROUP BY u.user_id, u.name, u.surname, u.email
  HAVING SUM(t.amount) > 500
  ORDER BY total_gastado DESC
  )

  SELECT *
  FROM VIP_Stats;

SELECT fecha,
ROUND(total_ventas,2) AS Ventas_Hoy,
  CASE 
    WHEN LAG(fecha) OVER (ORDER BY fecha) = DATE_SUB(fecha, INTERVAL 1 DAY) 
      THEN ROUND(LAG(total_ventas) OVER (ORDER BY fecha),2) 
    ELSE NULL
  END AS Ventas_Ayer,
  CASE 
    WHEN LAG(fecha) OVER (ORDER BY fecha) = DATE_SUB(fecha, INTERVAL 1 DAY) 
      THEN ROUND(SAFE_DIVIDE((total_ventas - LAG(total_ventas) OVER (ORDER BY fecha)), (LAG(total_ventas) OVER (ORDER BY     fecha)))* 100,2) 
    ELSE NULL
  END AS Diff_Porcentual
FROM `sprint3-analytics-fede-martine.sprint3_gold.mv_daily_sales`
ORDER BY fecha DESC;

SELECT fecha, 
ROUND(total_ventas,2) AS Ventas_Hoy,
ROUND(SUM(total_ventas) OVER (
    PARTITION BY EXTRACT(YEAR FROM fecha)
    ORDER BY fecha
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
),2) AS Ventas_Acumuladas
FROM `sprint3-analytics-fede-martine.sprint3_gold.mv_daily_sales`;

WITH tabla_tres_transactions AS (
SELECT 
user_id, 
transaction_id, 
timestamp, 
amount,
ROW_NUMBER() OVER (
    PARTITION BY user_id
    ORDER BY timestamp, transaction_id
) AS num_transaction
FROM `sprint3-analytics-fede-martine.sprint3_gold.fact_transactions_optimized`
QUALIFY num_transaction BETWEEN 1 AND 3
),

info_tercera_transaccion AS (
  SELECT 
  user_id,
  timestamp,
  amount
  FROM tabla_tres_transactions
  WHERE num_transaction =3
  
)

SELECT 
ttt.user_id,
CONCAT(u.name, " ", u.surname) AS nombre_completo,
u.email,
itt.timestamp AS fecha,
itt.amount AS importe,
ROUND(AVG(ttt.amount),2) AS avg_amount
FROM tabla_tres_transactions AS ttt
  JOIN info_tercera_transaccion AS itt
  ON ttt.user_id = itt.user_id
    JOIN `sprint3-analytics-fede-martine.sprint3_silver.users_combined` AS u
    ON itt.user_id = u.user_id
GROUP BY ttt.user_id, nombre_completo, u.email, fecha, importe
ORDER BY user_id; 


CREATE OR REPLACE TABLE `sprint3-analytics-fede-martine.sprint3_gold.dim_transactions_flat` AS 
SELECT t.transaction_id, 
DATE(t.timestamp) AS transaction_date,
t.amount,
p.product_id,
p.name,
p.price
FROM sprint3-analytics-fede-martine.sprint3_silver.transactions_clean AS t 
CROSS JOIN UNNEST(product_ids) AS product_id
JOIN sprint3-analytics-fede-martine.sprint3_silver.products_clean AS p 
ON product_id = p.product_id
WHERE declined = 0;

SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_gold.dim_transactions_flat`;

SELECT name AS product_name, COUNT(product_id) AS quantity_products
FROM `sprint3-analytics-fede-martine.sprint3_gold.dim_transactions_flat`
GROUP BY product_id, name
ORDER BY quantity_products DESC
LIMIT 5;

CREATE FUNCTION sprint3_gold.calculate_tax (
  price FLOAT64
)
RETURNS FLOAT64
AS (
  price + (price * 0.21)
);

CREATE OR REPLACE TABLE `sprint3-analytics-fede-martine.sprint3_gold.dim_transactions_flat` AS
SELECT t.transaction_id,
DATE(t.timestamp) AS transaction_date,
t.amount,
p.product_id,
p.name,
p.price,
ROUND(sprint3_gold.calculate_tax(p.price),2) AS product_price_tax_inc
FROM sprint3-analytics-fede-martine.sprint3_silver.transactions_clean AS t
CROSS JOIN UNNEST(product_ids) AS product_id
JOIN sprint3-analytics-fede-martine.sprint3_silver.products_clean AS p
ON product_id = p.product_id
WHERE declined = 0;

SELECT *
FROM `sprint3-analytics-fede-martine.sprint3_gold.dim_transactions_flat`;

