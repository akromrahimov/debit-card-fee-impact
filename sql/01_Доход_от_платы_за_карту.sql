-- =====================================================================
-- Кейс «Плата за карту Classic: заработали или потеряли?»
-- Пункт 1. Доход от платы за карту Classic (апрель–июль)
-- База: Bank Analytics Lab (PostgreSQL)
-- =====================================================================

--* Тариф дебетовой карты Classic с 01.04.2026 по 31.07.2026 (апрель–июль)
SELECT p.product_id, product_name, pt.valid_from, pt.valid_to, pt.monthly_fee_uzs, pt.condition_note
FROM products p
JOIN product_tariffs pt
	ON p.product_id = pt.product_id 
WHERE p.product_type = 'debit_card'
	AND pt.valid_from >= '2026-04-01' AND pt.valid_to < '2026-08-01';
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* Доход от платы за обслуживание карты «Дебетовая карта Classic» за апрель–июль: 852 700 000 сум.
SELECT
	to_char(txn_ts, 'FMMonth') AS MONTH,
	EXTRACT(MONTH FROM txn_ts) AS month_number,
	sum(amount_uzs) AS month_income,
	sum(sum(amount_uzs)) OVER() AS total_income
FROM transactions
WHERE txn_type = 'fee'
	AND txn_ts::date >= '2026-04-01' AND txn_ts::date  < '2026-08-01'
	AND amount_uzs = '10000'
GROUP BY MONTH, month_number, amount_uzs
ORDER BY month_number;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* Количество уникальных клиентов, плативших за обслуживание карты Classic в апреле–июле: 25 048.
WITH step_1 AS 
	(SELECT
a.client_id, a.account_id, a.product_id, t.txn_ts, c.is_test
FROM accounts a
JOIN transactions t 
	ON a.account_id = t.account_id
JOIN clients c 
	ON a.client_id = c.client_id 
WHERE t.txn_type = 'fee'
	AND t.txn_ts::date >= '2026-04-01' AND t.txn_ts::date  < '2026-08-01'
	AND a.product_id = 1
	AND c.is_test = FALSE)

SELECT count(DISTINCT client_id) AS total_distinct_clients
FROM step_1;
