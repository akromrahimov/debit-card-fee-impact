-- =====================================================================
-- Кейс «Плата за карту Classic: заработали или потеряли?»
-- Пункт 5. Смягчение условий с 1 августа: помогло ли оно
-- База: Bank Analytics Lab (PostgreSQL)
-- =====================================================================

-- * АВГУСТОВСКОЕ СМЯГЧЕНИЕ: ПОМОГЛО?
-- Тарифы карты Classic
SELECT 
	p.product_name,
	pt.valid_from,
	pt.valid_to,
	pt.monthly_fee_uzs,
	pt.condition_note 
FROM products p 
JOIN product_tariffs pt
	ON p.product_id = pt.product_id
WHERE p.product_id = 1;
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ОТТОК В СЕГМЕНТЕ MASS ПОСЛЕ АВГУСТА
-- До платы (январь–февраль): 5,4–6%. Пик в марте–апреле: 7,7–8,1%, затем снижение: июль 6%.
-- После смягчения: август 4,9%, сентябрь 4,7%, ниже уровня января–февраля.
-- Снижение началось ещё в мае, до смягчения, поэтому это не только его эффект.
-- В сегментах middle и premium заметных изменений нет.
WITH step_1 AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status,
	c.income_segment 
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01'
	AND c.income_segment IN ('mass')),
	
step_2 AS (SELECT
	EXTRACT(YEAR FROM txn_dt) AS YEAR,
	EXTRACT(MONTH FROM txn_dt) AS month_number,
	client_id,
	txn_dt, 
	next_txn_dt, 
	days_between,
	income_segment
FROM step_1 
WHERE days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_number,
	income_segment,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number, income_segment),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	c.income_segment, 
	count(DISTINCT c.client_id) AS active_clients
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-12-01'
	AND c.income_segment IN ('mass')
GROUP BY YEAR, month_number, income_segment)
	
SELECT
	lc.YEAR,
	lc.month_number,
	lc.income_segment,
	lc.left_clients, 
	ac.active_clients,
	round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1) AS "доля оттока"
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.income_segment = ac.income_segment;
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ОТТОК ПО ЗАРПЛАТНОМУ СТАТУСУ ПОСЛЕ АВГУСТА
-- Незарплатные: январь–февраль 5,4–5,7%; март 7,5% (часть ушла из-за сбоя приложения на Android), апрель 7,7%, май–июнь 7%, июль 5,5%.
-- После смягчения: август 4,7%, сентябрь 4,5%, ниже уровня января–февраля. Снижение началось ещё в июле.
-- Зарплатные: весь период 2,2–2,8% (март 3,1% из-за того же сбоя), плата на них не повлияла.
WITH step_1 AS 
(SELECT 
	c.client_id,
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status,
	c.is_salary_client, 
	CASE WHEN c.is_salary_client = TRUE THEN 'active_salary'
		 ELSE 'no_active_salary'
		 END AS salary_status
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
	EXTRACT(YEAR FROM txn_dt) AS YEAR,
	EXTRACT(MONTH FROM txn_dt) AS month_number,
	client_id,
	txn_dt, 
	next_txn_dt, 
	days_between,
	salary_status
FROM step_1 
WHERE days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_number,
	salary_status,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number, salary_status),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	CASE WHEN c.is_salary_client = TRUE THEN 'active_salary'
		 ELSE 'no_active_salary'
		 END AS salary_status, 
	count(DISTINCT c.client_id) AS active_clients
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-12-01'
GROUP BY YEAR, month_number, salary_status)
	
SELECT
	lc.YEAR,
	lc.month_number,
	lc.salary_status,
	lc.left_clients, 
	ac.active_clients,
	round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1) AS "доля оттока"
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.salary_status = ac.salary_status
WHERE lc.salary_status = 'no_active_salary'; 
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ОБЩАЯ ДОЛЯ ОТТОКА ЗА 2026 ГОД
-- До платы (январь–февраль): 4,5–4,8%. Пик в марте–апреле: 6,2%. Июль: 4,6%.
-- После смягчения: август 4,0%, сентябрь 3,8%, ниже уровня до платы.
-- Отток снижается с мая.
-- Октябрь–ноябрь не учитываются: данные неполные из-за окна в 60 дней.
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
	EXTRACT(YEAR FROM txn_dt) AS YEAR,
	EXTRACT(MONTH FROM txn_dt) AS month_number,
	client_id,
	txn_dt, 
	next_txn_dt, 
	days_between
FROM step_1 
WHERE days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60)),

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
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-12-01'
GROUP BY YEAR, month_number)
	
SELECT
	lc.YEAR,
	lc.month_number,
	lc.left_clients, 
	ac.active_clients,
	round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1) AS "доля оттока"
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number; 
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ОБРАЩЕНИЯ ПО ТЕМЕ «КОМИССИИ И ТАРИФЫ» ПОСЛЕ ИЗМЕНЕНИЯ УСЛОВИЙ В АВГУСТЕ
-- Август: 4 332 (+1 749, +67,7% к июлю), всплеск после объявления новых условий.
-- Сентябрь: 2 832, октябрь–ноябрь: около 3 000 в месяц.
-- Это всё ещё выше уровня до платы (~2 130 в месяц в январе–марте).
WITH topic AS 
(SELECT
	to_char(c.call_start_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-01-01' AND c.call_start_ts::date  < '2026-12-01'
	AND ct.topic_name IN ('Комиссии и тарифы')
GROUP BY month_name, month_number, ct.topic_name)

SELECT month_name,
	topic_name,
	total_calls,
	round((total_calls - LAG(total_calls) over(ORDER BY month_number))::NUMERIC / (LAG(total_calls) over(ORDER BY month_number)) * 100.0, 1) AS pct
FROM topic
ORDER BY month_number;
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* НЕДОПОЛУЧЕННЫЙ ДОХОД ОТ ПЛАТЫ ПОСЛЕ СМЯГЧЕНИЯ УСЛОВИЙ В АВГУСТЕ
-- Июль — последний месяц до смягчения: 22 421 платящий, доход 224,2 млн сум.
-- Недополучено за месяц = доход в июле − доход в месяце.
-- Август–ноябрь: 155,4 + 151,4 + 147,5 + 143,5 ≈ 598 млн сум (≈150 млн в месяц).
-- Перестали платить все зарплатные клиенты (6 872) и незарплатные с тратами от 1 млн сум в месяц:
-- почти весь middle (−90%), весь premium и 44% mass. Из незарплатных mass по-прежнему платят 56%.
-- Оценка осторожная: без смягчения число платящих, скорее всего, продолжило бы расти.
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
ORDER BY month_number),

july AS (
SELECT monthly_clients AS july_clients
FROM fee_income
WHERE month_number = 7
)

SELECT
	SUM((j.july_clients - f.monthly_clients) * 10000) AS forgone_fee_income
FROM fee_income f
CROSS JOIN july j
WHERE f.month_number BETWEEN 8 AND 11;
