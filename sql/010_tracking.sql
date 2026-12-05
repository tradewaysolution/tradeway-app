-- Трекинг рейсов (этап 1, подзадача 3.1). Только добавляет новое, существующие таблицы и данные не меняет.
-- Трекинг ведётся по заказам с расчётом (deals). Старые рейсы из таблицы trips не трогаем.

-- 1. Ссылки и водитель по заказу. Телефон водителя хранится только здесь, в базе.
create table if not exists public.track_links (
  deal_id      uuid primary key references public.deals(id) on delete cascade,
  driver_token text not null unique default replace(replace(rtrim(encode(extensions.gen_random_bytes(18), 'base64'), '='), '+', '-'), '/', '_'),
  client_token text not null unique default replace(replace(rtrim(encode(extensions.gen_random_bytes(18), 'base64'), '='), '+', '-'), '/', '_'),
  driver_name  text,
  driver_phone text,
  created_at   timestamptz not null default now()
);

-- 2. История рейса: каждая отметка водителя или менеджера.
create table if not exists public.track_events (
  id         uuid primary key default gen_random_uuid(),
  deal_id    uuid not null references public.deals(id) on delete cascade,
  status     text not null check (status in ('loaded','moving','border','customs','unloaded','delay','note')),
  city       text,
  lat        numeric,
  lon        numeric,
  note       text,
  source     text not null default 'manager' check (source in ('driver','manager')),
  created_at timestamptz not null default now()
);
create index if not exists track_events_deal_idx on public.track_events (deal_id, created_at desc);

-- Доступ к таблицам: только для вошедших в CRM, как у остальных таблиц.
alter table public.track_links  enable row level security;
alter table public.track_events enable row level security;
drop policy if exists "only logged in" on public.track_links;
drop policy if exists "only logged in" on public.track_events;
create policy "only logged in" on public.track_links  for all to authenticated using (true) with check (true);
create policy "only logged in" on public.track_events for all to authenticated using (true) with check (true);

-- 3. Узкие «двери» для страниц водителя и клиента (без входа, по секретному коду из ссылки).
-- Отдают только маршрут, даты и статусы: без клиента, сумм, перевозчика и данных водителя.

-- Страница водителя: что показать.
create or replace function public.track_driver_view(p_token text)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'title', d.title, 'start_date', d.start_date, 'end_date', d.end_date,
    'events', coalesce((select json_agg(json_build_object('status', e.status, 'city', e.city, 'note', e.note, 'at', e.created_at) order by e.created_at desc)
                        from (select * from track_events where deal_id = d.id order by created_at desc limit 20) e), '[]'::json))
  from track_links l join deals d on d.id = l.deal_id
  where l.driver_token = p_token and length(p_token) >= 20;
$$;

-- Страница водителя: отметить статус. «Выгрузился» сам ставит дату выгрузки, если её нет.
create or replace function public.track_driver_post(p_token text, p_status text, p_city text default null, p_lat numeric default null, p_lon numeric default null, p_note text default null)
returns json language plpgsql security definer set search_path = public as $$
declare v_deal uuid;
begin
  select deal_id into v_deal from track_links where driver_token = p_token and length(p_token) >= 20;
  if v_deal is null then return json_build_object('ok', false, 'error', 'link'); end if;
  if p_status not in ('loaded','moving','border','customs','unloaded','delay') then return json_build_object('ok', false, 'error', 'status'); end if;
  if (select count(*) from track_events where deal_id = v_deal and created_at > now() - interval '1 hour') >= 30 then
    return json_build_object('ok', false, 'error', 'too_many');
  end if;
  insert into track_events (deal_id, status, city, lat, lon, note, source)
  values (v_deal, p_status, left(nullif(trim(p_city), ''), 80), p_lat, p_lon, left(nullif(trim(p_note), ''), 300), 'driver');
  if p_status = 'unloaded' then update deals set end_date = current_date where id = v_deal and end_date is null; end if;
  return json_build_object('ok', true);
end $$;

-- Страница клиента: статус и путь груза. Только город, без координат.
create or replace function public.track_client_view(p_token text)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'title', d.title, 'start_date', d.start_date, 'end_date', d.end_date,
    'events', coalesce((select json_agg(json_build_object('status', e.status, 'city', e.city, 'at', e.created_at) order by e.created_at)
                        from track_events e where e.deal_id = d.id and e.status <> 'note'), '[]'::json))
  from track_links l join deals d on d.id = l.deal_id
  where l.client_token = p_token and length(p_token) >= 20;
$$;

revoke all on function public.track_driver_view(text) from public;
revoke all on function public.track_driver_post(text, text, text, numeric, numeric, text) from public;
revoke all on function public.track_client_view(text) from public;
grant execute on function public.track_driver_view(text) to anon, authenticated;
grant execute on function public.track_driver_post(text, text, text, numeric, numeric, text) to anon, authenticated;
grant execute on function public.track_client_view(text) to anon, authenticated;
