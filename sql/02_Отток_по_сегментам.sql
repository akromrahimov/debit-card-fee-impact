-- =====================================================================
-- Кейс «Плата за карту Classic: заработали или потеряли?»
-- Пункт 2. Отток: кто ушёл из-за платы (платформы, сегмент ценности, тип занятости, зарплатный статус)
-- База: Bank Analytics Lab (PostgreSQL)
-- =====================================================================

--* ОТТОК КЛИЕНТОВ ПО ПЛАТФОРМАМ (ФЕВРАЛЬ И МАРТ 2026)
-- Android: февраль 4,6% → март 6,6% (+2,0 п.п.).
-- iOS: февраль 3,8% → март 4,5% (+0,7 п.п.).
-- Рост оттока у Android на 1,3 п.п. больше, чем у iOS. Скорее всего, это связано со сбоем входа
-- в новой версии Android 5.2.0 (вышла 10.03.2026), из-за которого вырос и поток звонков в КЦ.
-- У iOS сбоя не было, но отток тоже вырос, значит, сбой объясняет только часть мартовского роста.
-- Возможные общие причины: очередь в КЦ, ожидание новой платы за карту с 1 апреля, сезонность. Требует проверки.
-- Сравнение сделано только по клиентам, которые пользуются приложением (Android и iOS).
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
	
client_platform AS 
(SELECT 
	DISTINCT client_id, platform
FROM app_activity_daily
WHERE activity_date >= '2026-02-01' AND activity_date < '2026-04-01'
	AND platform IN ('android', 'ios')),
	
step_2 AS (SELECT
	EXTRACT(YEAR FROM s.txn_dt) AS YEAR,
	EXTRACT(MONTH FROM s.txn_dt) AS month_number,
	s.client_id,
	s.txn_dt, 
	s.next_txn_dt, 
	s.days_between, 
	cp.platform 
FROM step_1 s
JOIN client_platform cp 
	ON s.client_id = cp.client_id
WHERE s.days_between > 60
	OR (s.next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - s.txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_number,
	platform,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number, platform),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	cp.platform,
	count(DISTINCT c.client_id) AS active_clients
FROM clients c
JOIN accounts a
	ON c.client_id = a.client_id
JOIN client_platform cp 
	ON c.client_id = cp.client_id 
JOIN transactions t 
	ON a.account_id = t.account_id
WHERE c.is_test = FALSE
	AND t.txn_type IN ('p2p_out', 'purchase', 'cash_withdrawal', 'topup')
	AND t.status = 'completed'
	AND t.txn_ts::date >= '2026-02-01' AND t.txn_ts::date < '2026-04-01'
GROUP BY YEAR, month_number, cp.platform)
	
SELECT
	lc.YEAR,
	lc.month_number,
	lc.platform,
	lc.left_clients, 
	ac.active_clients,
	round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1) AS "доля оттока"
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.platform = ac.platform;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ОТТОК ПО СЕГМЕНТУ ЦЕННОСТИ (income_segment) ЯНВАРЬ-ИЮЛЬ
-- mass: янв 5,4% → фев 6,0% → мар 7,7% → апр 8,1% → май 7,2% → июн 7,0%.
-- После 1 апреля отток в mass остаётся повышенным три месяца подряд (7–8% против 5,4–6,0% до марта).
-- middle: фев 2,8% → мар 3,6% → апр 3,0% → май 2,6%: после марта вернулся к норме.
-- premium: 1,0–1,7% весь период, заметного влияния нет.
-- Вывод: мартовский рост есть во всех сегментах (сбой Android), но устойчивый рост после
-- введения платы — только в mass. Плата сильнее всего ударила по клиентам с невысоким доходом.                    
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
	AND c.income_segment IN ('mass', 'premium', 'middle')),
	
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
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-08-01'
	AND c.income_segment IN ('mass', 'premium', 'middle')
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
--* ОТТОК ПО ТИПУ ЗАНЯТОСТИ (employment_type) ЯНВАРЬ-ИЮЛЬ
-- Рост оттока с февраля на март был во всех основных группах:
-- ИП: 4,5% → 6,5% (+2,0 п.п.)
-- Самозанятые: 5,0% → 6,8% (+1,8 п.п.)
-- Наёмные: 4,8% → 5,9% (+1,1 п.п.)
-- Значит, в марте действовал общий фактор, не связанный с типом занятости.
-- После 1 апреля чёткой разницы между группами нет: к маю–июню отток снижается до 5–6%.
-- Пенсионеры (апр 8,2%) и студенты — очень маленькие группы (~230 и ~25 активных клиентов),
-- колебания в них — шум, выводы по ним не делаем.
-- Вывод: тип занятости не объясняет реакцию на плату.                              
WITH step_1 AS 
(SELECT 
	c.client_id, 
	a.account_id, 
	t.txn_ts AS txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts) AS next_txn_dt, 
	LEAD(t.txn_ts) over(PARTITION BY c.client_id ORDER BY t.txn_ts)::date - t.txn_ts::date AS days_between,
	t.txn_type, 
	t.status,
	c.employment_type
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
	employment_type
FROM step_1 
WHERE days_between > 60
	OR (next_txn_dt IS NULL AND (SELECT max(txn_ts)::date FROM transactions) - txn_dt::date > 60)),

left_c AS (SELECT
	YEAR,
	month_number,
	employment_type,
	count (DISTINCT client_id) AS left_clients
FROM step_2 
GROUP BY YEAR, month_number, employment_type),

active_c AS 
(SELECT
	EXTRACT(YEAR FROM t.txn_ts) AS YEAR,
	EXTRACT(MONTH FROM t.txn_ts) AS month_number,
	c.employment_type, 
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
GROUP BY YEAR, month_number, c.employment_type )
	
SELECT
	lc.YEAR,
	lc.month_number,
	lc.employment_type,
	lc.left_clients, 
	ac.active_clients,
	round(lc.left_clients::NUMERIC / ac.active_clients * 100.0, 1) AS "доля оттока"
FROM left_c lc
JOIN active_c ac 
	ON lc.YEAR = ac.YEAR
	AND lc.month_number = ac.month_number
	AND lc.employment_type = ac.employment_type;
-------------------------------------------------------------------------------------------------------------------------------------------------------------------                                  
--* ОТТОК ПО ЗАРПЛАТНОМУ СТАТУСУ (is_salary_client) ЯНВАРЬ-ИЮЛЬ
-- Без зарплаты: янв 5,4% → фев 5,7% → мар 7,5% → апр 7,7% → май 7,0% → июн 7,0% — повышен апрель–июнь.
-- Зарплатные: янв 2,2% → фев 2,7% → мар 3,1% → апр 2,8% → май 2,2% — к маю вернулся к норме.
-- Вывод: плата повлияла на клиентов без зарплаты в банке. Зарплатным клиентам карта нужна
-- для получения зарплаты, поэтому они не уходят даже при плате.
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
	AND t.txn_ts::date >= '2026-01-01' AND t.txn_ts::date < '2026-08-01'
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
	AND lc.salary_status = ac.salary_status;
