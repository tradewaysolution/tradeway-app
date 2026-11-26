-- Налог 2026 года: везде 18% от прибыли (доход − расход). Ставки 5% в 2026 году нет.
-- Запускать в Supabase → SQL Editor. Делать в два шага.

-- ШАГ 1. Только посмотреть, что изменится (ничего не меняет).
-- Выделите этот блок и нажмите Run.
select 'Заказ с расчётом' as что, title as название, start_date as загрузка,
       tax_rate as было, 0.18 as станет
from deals
where tax_rate <> 0.18
  and (start_date >= '2026-01-01' or (start_date is null and created_at >= '2026-01-01'))
union all
select 'Рейс', coalesce(city, ''), loading_date,
       tax_eur, round(0.18 * greatest(0, coalesce(income_eur, 0) - coalesce(cost_eur, 0)), 2)
from trips
where loading_date >= '2026-01-01'
  and coalesce(tax_eur, 0) <> round(0.18 * greatest(0, coalesce(income_eur, 0) - coalesce(cost_eur, 0)), 2)
order by 3;

-- ШАГ 2. Поменять. Выделите блок от begin до commit и нажмите Run.
begin;
update deals set tax_rate = 0.18
where tax_rate <> 0.18
  and (start_date >= '2026-01-01' or (start_date is null and created_at >= '2026-01-01'));
update trips set tax_eur = round(0.18 * greatest(0, coalesce(income_eur, 0) - coalesce(cost_eur, 0)), 2)
where loading_date >= '2026-01-01'
  and coalesce(tax_eur, 0) <> round(0.18 * greatest(0, coalesce(income_eur, 0) - coalesce(cost_eur, 0)), 2);
commit;
