-- =====================================================================
-- Кейс «Плата за карту Classic: заработали или потеряли?»
-- Пункт 3. Нагрузка на контакт-центр: звонки по теме «Комиссии и тарифы», SL, часы операторов, жалобы
-- База: Bank Analytics Lab (PostgreSQL)
-- =====================================================================

--* НАГРУЗКА НА КЦ: ЗВОНКИ ПО ТЕМЕ «КОМИССИИ И ТАРИФЫ»
-- После введения платы за карту звонки по теме выросли: март 2 233 → апрель 9 560 (+7 327; +328,1%).
-- Второй всплеск — в августе, после изменения условий: июль 2 583 → август 4 332 (+1 749; +67,7%).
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

SELECT 
	month_name,
	topic_name,
	total_calls, 
	round((total_calls - LAG(total_calls) over(ORDER BY month_number))::NUMERIC / (LAG(total_calls) over(ORDER BY month_number)) * 100.0, 1) AS pct
FROM topic
ORDER BY month_number;
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* «КОМИССИИ И ТАРИФЫ» ПО ДНЯМ АПРЕЛЯ
-- С 1 по 20 апреля — 270–600 звонков в день (провалы — выходные), пик 20 апреля — 602.
-- С 21 апреля поток резко снизился (194) и к концу месяца упал до 78 в день.
SELECT
	EXTRACT(DAY FROM c.call_start_ts) AS day_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-04-01' AND c.call_start_ts::date  < '2026-05-01'
	AND ct.topic_name IN ('Комиссии и тарифы')
GROUP BY day_number, ct.topic_name;
---------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ЛИШНИЕ ЗВОНКИ ПО ТЕМЕ «КОМИССИИ И ТАРИФЫ» (АПРЕЛЬ–ИЮЛЬ)
-- Обычный уровень — среднее за январь–март: 2 131 звонок в месяц (все статусы звонков).
-- Лишние звонки = факт месяца − обычный уровень:
-- апрель 7 429 → май 2 322 → июнь 349 → июль 452. Всего за апрель–июль: 10 552 лишних звонка.
WITH jan_march_calls AS 
(SELECT
	EXTRACT(YEAR FROM c.call_start_ts) AS YEAR,
	to_char(c.call_start_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-01-01' AND c.call_start_ts::date  < '2026-04-01'
	AND ct.topic_name IN ('Комиссии и тарифы')
GROUP BY YEAR, month_name, month_number, ct.topic_name),

avg_jan_march_calls AS 
(SELECT 
	YEAR,
	round(AVG(total_calls),0) avg_calls 
FROM jan_march_calls
GROUP BY year),

apr_july_calls AS 
(SELECT
	EXTRACT(YEAR FROM c.call_start_ts) AS YEAR,
	to_char(c.call_start_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-04-01' AND c.call_start_ts::date  < '2026-08-01'
	AND ct.topic_name IN ('Комиссии и тарифы')
GROUP BY YEAR, month_name, month_number, ct.topic_name)

SELECT
	ajmc.YEAR, ajc.month_name, ajc.topic_name, ajc.total_calls,
	(ajc.total_calls - ajmc.avg_calls) AS excess_calls,
	sum(ajc.total_calls - ajmc.avg_calls) over() AS total_excess_calls
FROM avg_jan_march_calls ajmc
JOIN apr_july_calls ajc
	ON ajmc.YEAR = ajc.YEAR
ORDER BY ajc.month_number;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* SERVICE LEVEL ПО МЕСЯЦАМ
-- Обычный уровень — среднее за январь–февраль: 69,1% (март не берём, там был сбой Android).
-- Апрель: 57,8% (−11,3 п.п.). Волна звонков о тарифах ухудшила SL для всех клиентов.
WITH step_1 AS
(SELECT
    to_char(call_start_ts, 'FMMonth') AS month_name,
    EXTRACT(MONTH FROM call_start_ts) AS month_number,
    count(*) FILTER(WHERE call_result = 'answered' AND wait_sec <= 20) AS "количество отвеченных <= 20",
    count(*) FILTER(WHERE call_result IN('abandoned', 'answered')) AS "общее количество звонков",
    round(count(*) FILTER(WHERE call_result = 'answered' AND wait_sec <= 20) * 100.0 /
    count(*) FILTER(WHERE call_result IN('abandoned', 'answered')) , 1) AS "доля отвеченных <= 20"
FROM calls
WHERE call_start_ts::date >= '2026-01-01' AND call_start_ts::date < '2026-12-01'
AND direction = 'inbound'
GROUP BY month_name, month_number)

SELECT
    month_name,
    month_number,
    "доля отвеченных <= 20"
FROM step_1
ORDER BY month_number;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ЧАСЫ РАБОТЫ ОПЕРАТОРОВ НА ЛИШНИЕ ЗВОНКИ (АПРЕЛЬ–ИЮЛЬ)
-- Обычный уровень отвеченных звонков по теме — 1 866 в месяц (среднее за январь–март).
-- Часы = лишние отвеченные звонки × AHT темы за месяц / 3 600.
-- Итого 827 часов работы операторов — примерно 5 операторов на полный месяц (при ~160 ч/мес).
-- Учитываются только отвеченные звонки: брошенные и решённые в IVR время оператора не занимают.
WITH jan_march_answered_calls AS  
(SELECT
	EXTRACT(YEAR FROM c.call_start_ts) AS YEAR,
	to_char(c.call_start_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-01-01' AND c.call_start_ts::date  < '2026-04-01'
	AND c.call_result = 'answered'
	AND ct.topic_name = 'Комиссии и тарифы'
GROUP BY YEAR, month_name, month_number, ct.topic_name),

avg_jan_march_answered_calls AS 
(SELECT 
	YEAR,
	round(AVG(total_calls),0) avg_calls 
FROM jan_march_answered_calls
GROUP BY YEAR),

apr_july_answered_calls AS 
(SELECT
	EXTRACT(YEAR FROM c.call_start_ts) AS YEAR,
	to_char(c.call_start_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
	ct.topic_name,
	count(c.call_id) AS total_calls
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.direction = 'inbound'
	AND c.call_start_ts::date >= '2026-04-01' AND c.call_start_ts::date  < '2026-08-01'
	AND c.call_result = 'answered'
	AND ct.topic_name = 'Комиссии и тарифы'
GROUP BY YEAR, month_name, month_number, ct.topic_name),

ex_calls AS (SELECT
	ajmc.YEAR, ajc.month_name, ajc.month_number, ajc.topic_name, ajc.total_calls,
	(ajc.total_calls - ajmc.avg_calls) AS excess_calls
FROM avg_jan_march_answered_calls ajmc
JOIN apr_july_answered_calls ajc
	ON ajmc.YEAR = ajc.YEAR
ORDER BY ajc.month_number),

avg_aht_apr_july AS (SELECT
	EXTRACT(YEAR FROM c.call_start_ts) AS YEAR ,
    to_char(c.call_start_ts, 'FMMonth') AS month_name,
    EXTRACT(MONTH FROM c.call_start_ts) AS month_number,
    round(avg(c.talk_sec + c.hold_sec + c.acw_sec),0) AS avg_aht_sec
FROM calls c
JOIN call_topics ct 
	ON c.topic_id = ct.topic_id
WHERE c.call_start_ts::date >= '2026-04-01' AND c.call_start_ts::date < '2026-08-01'
    AND c.direction = 'inbound'
    AND c.call_result = 'answered'
    AND ct.topic_name IN ('Комиссии и тарифы')
GROUP BY YEAR, month_name, month_number)

SELECT 
	ec.YEAR,
	ec.month_name,
	round(ec.excess_calls * (aa.avg_aht_sec / 3600), 0) AS aht_hours_to_excess_calls,
	sum(round(ec.excess_calls * (aa.avg_aht_sec / 3600), 0)) over() AS total_aht_hours_to_excess_calls
FROM ex_calls ec
JOIN avg_aht_apr_july  aa 
	ON ec.YEAR = aa.YEAR 
	AND ec.month_number = aa.month_number
ORDER BY ec.month_number;
----------------------------------------------------------------------------------------------------------------------------------------------------------------
--* ЖАЛОБЫ В КАТЕГОРИИ «КОМИССИИ И ТАРИФЫ» ПО МЕСЯЦАМ
-- До платы: 0–5 в месяц. После введения платы: апрель 523, май 298, июнь 166.
-- С июля снова 0–4 в месяц (февраль и октябрь — 0): всплеск звонков в августе жалоб не вызвал.
SELECT 
	to_char(c.created_ts, 'FMMonth') AS month_name,
	EXTRACT(MONTH FROM c.created_ts) AS month_number,
	count(*) AS total_complaints 
FROM complaints c
WHERE c.created_ts::date >= '2026-01-01' and c.created_ts::date < '2026-12-01'
	AND c.category = 'Комиссии и тарифы'
GROUP BY month_name, month_number
ORDER BY month_number;
