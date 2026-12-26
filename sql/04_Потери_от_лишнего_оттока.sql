-- =====================================================================
-- Кейс «Плата за карту Classic: заработали или потеряли?»
-- Пункт 4. Потери от лишнего оттока и сравнение с доходом от платы (апрель–ноябрь)
-- База: Bank Analytics Lab (PostgreSQL)
-- =====================================================================

-- * ПОТЕРИ
-- Из-за платы банк потерял примерно 704 клиента сверх обычного оттока. Этот отток мы сравнивали с январём–февралём, когда платы ещё не было.
-- Ушедший клиент приносил банку в среднем 1 266 сум в месяц: 1% с покупок плюс комиссии минус кешбэк. 
-- До конца ноября банк недополучил от этих клиентов около 5,6 млн сум.
-- За то же время плата за карту принесла 1 151,6 млн сум. Это примерно в 206 раз больше потерь.
-- Итог: в деньгах плата себя окупила, чистый результат — около +1 146 млн сум.
-- Допущения: доход клиента = 1% от покупок + fee − кешбэк; средний доход взят по всем клиентам, ушедшим в апреле–июле, за январь–март; 
-- клиент перестаёт приносить доход со следующего месяца после ухода; горизонт — до 30.11.2026, потому что дальше данных нет. 
-- Затраты контакт-центра и долгосрочная ценность клиента, например будущие кредиты, не учтены. С ними потери были бы выше.
WITH step_1 AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01'),
	
step_2 AS (SELECT
	EXTRACT(YEAR FROM s.txn_dt) AS YEAR,
	EXTRACT(MONTH FROM s.txn_dt) AS month_number,
	s.client_id,
	s.txn_dt, 
	s.next_txn_dt, 
	s.days_between
FROM step_1 s
WHERE s.days_between > 60
	OR (s.next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - s.txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_number,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	count(DISTINCT c.client_id) AS active_clients
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-08-01'
GROUP BY YEAR, month_number), 
	
normal_level_churn_jan_feb AS (SELECT
	lc.YEAR,
	avg(round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1)) AS normal_level
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
WHERE lc.month_number IN (1, 2)
GROUP BY lc.YEAR)

SELECT 
	lc.YEAR, 
	lc.month_number,
	lc.left_clients - round(ac.active_clients * nl.normal_level / 100, 0) AS excess_churned, 
	sum(lc.left_clients - round(ac.active_clients * nl.normal_level / 100, 0)) over() AS total_excess_churned
FROM left_c lc
JOIN active_c ac
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
JOIN normal_level_churn_jan_feb nl
	ON ac.YEAR = nl.YEAR
WHERE lc.month_number IN (4,5,6,7)
ORDER BY lc.month_number;
---------------------------------------------------------------------------------------------------------------------------------------------------------
-- * УШЕДШИЕ КЛИЕНТЫ ЗА АПРЕЛЬ–ИЮЛЬ
WITH step_1 AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-04-01')

SELECT
	DISTINCT client_id AS churned_clients
FROM step_1 
WHERE (days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60))
	AND txn_dt::date  >= '2026-04-01'
	AND txn_dt::date < '2026-08-01'
ORDER BY churned_clients ;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
-- * ОБЩАЯ СУММА ПОТЕРЬ ЗА АПРЕЛЬ–НОЯБРЬ
-- Потеря = лишние ушедшие × средний доход клиента в месяц (1 266 сум) × месяцы без дохода до конца ноября (11 − номер месяца ухода).
WITH step_1 AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01'),
	
step_2 AS (SELECT
	EXTRACT(YEAR FROM s.txn_dt) AS YEAR,
	to_char(s.txn_dt, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM s.txn_dt) AS month_number,
	s.client_id,
	s.txn_dt, 
	s.next_txn_dt, 
	s.days_between
FROM step_1 s
WHERE s.days_between > 60
	OR (s.next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - s.txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_name,
	month_number,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number,month_name),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	to_char(t.txn_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	count(DISTINCT c.client_id) AS active_clients
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-08-01'
GROUP BY YEAR, month_number, month_name), 
	
normal_level_churn_jan_feb AS (SELECT
	lc.YEAR,
	avg(round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1)) AS normal_level
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.month_name = ac.month_name
WHERE lc.month_number IN (1, 2)
GROUP BY lc.YEAR),

total_excess AS (SELECT 
	lc.YEAR,
	lc.month_name,
	lc.month_number,
	lc.left_clients - round(ac.active_clients * nl.normal_level / 100, 0) AS excess_churned, 
	sum(lc.left_clients - round(ac.active_clients * nl.normal_level / 100, 0)) over() AS total_excess_churned
FROM left_c lc
JOIN active_c ac
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.month_name = ac.month_name
JOIN normal_level_churn_jan_feb nl
	ON ac.YEAR = nl.YEAR
WHERE lc.month_number IN (4,5,6,7)
ORDER BY lc.month_number),

operations AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-04-01'),

clients_churn AS (SELECT
	DISTINCT client_id AS churned_clients
FROM operations 
WHERE (days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60))
	AND txn_dt::date  >= '2026-04-01'
	AND txn_dt::date < '2026-08-01'),

income AS (SELECT cc.churned_clients,
	(
	 COALESCE(sum(t.amount_uzs) FILTER(WHERE t.txn_type = 'purchase'), 0) * 0.01 +
	 COALESCE(sum(t.amount_uzs) FILTER(WHERE t.txn_type = 'fee'),0) -
	 COALESCE(sum(t.amount_uzs) FILTER(WHERE t.txn_type = 'cashback'),0)
	 ) AS client_income
FROM clients_churn cc 
JOIN clients c
	ON cc.churned_clients = c.client_id
JOIN accounts a 
	ON cc.churned_clients = a.client_id
LEFT JOIN transactions t
	ON a.account_id = t.account_id
	AND t.txn_type IN ('purchase', 'fee', 'cashback')  
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01'
	AND t.txn_ts::date < '2026-04-01'
WHERE c.registration_date < '2026-04-01'
GROUP BY cc.churned_clients
ORDER BY cc.churned_clients),

avg_income AS (SELECT
	round(sum(client_income) / count(churned_clients) / 3 , 0) AS avg_client_monthly_income
FROM income)

SELECT
	te.month_name,
	te.excess_churned,
	11 - te.month_number AS lost_months,
	te.excess_churned * ai.avg_client_monthly_income * (11 - te.month_number) AS "потеря"
FROM total_excess te 
CROSS JOIN avg_income ai

UNION ALL 

SELECT 
	'Итого',
	sum(te.excess_churned),
	NULL,
	sum(te.excess_churned * ai.avg_client_monthly_income * (11 - te.month_number))
FROM total_excess te
CROSS JOIN avg_income ai;
--------------------------------------------------------------------------------------------------------------------------------------------------------------	
-- * ОБЩИЙ ДОХОД ОТ ПЛАТЫ ЗА ОБСЛУЖИВАНИЕ КАРТЫ CLASSIC ЗА АПРЕЛЬ–НОЯБРЬ: 1 151 610 000 сум.
-- В строке «Итого» monthly_clients — это число платежей, а не уникальных клиентов.
WITH fee_income AS (SELECT 
	to_char(t.txn_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	count(c.client_id) AS monthly_clients,
	sum(t.amount_uzs) AS monthly_fee_income
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN products p 
	ON a.product_id = p.product_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND p.product_id = 1
	AND t.txn_type IN ('fee')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-04-01'
	AND t.txn_ts::date < '2026-12-01'
GROUP BY month_name, month_number
ORDER BY month_number)

SELECT 
	month_name,
	monthly_clients,
	monthly_fee_income
FROM fee_income 

UNION ALL 

SELECT 
	'Итого',
	sum(monthly_clients),
	sum(monthly_fee_income)
FROM fee_income;
