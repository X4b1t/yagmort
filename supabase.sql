begin;
-- Схема базы данных парка «Яг-Морт» для Supabase.
-- Выполнить один раз: Supabase → SQL Editor → New query → вставить → Run.

-- Брони
create table if not exists public.bookings (
  id            text primary key check (length(id) between 16 and 64),
  created_at    timestamptz not null default now(),
  place_id      text,
  svc_id        text,
  item_name     text not null check (length(item_name) <= 120),
  date          date not null,
  guests        int  not null check (guests between 1 and 50),
  pet           boolean not null default false,
  late          boolean not null default false,
  name          text not null check (length(name) between 1 and 100),
  phone         text not null check (length(phone) between 10 and 30),
  comment       text check (length(comment) <= 1000),
  base          int  not null default 0 check (base >= 0),
  total         int  not null default 0 check (total >= 0),
  coins_spent   int  not null default 0 check (coins_spent >= 0),
  ref_discount  int  not null default 0 check (ref_discount between 0 and 500),
  ref_by        text check (length(ref_by) <= 12),
  gift          boolean not null default false,
  loyalty_code  text check (length(loyalty_code) <= 12),
  status        text not null default 'new' check (status in ('new','confirmed','checkedin','done','cancelled'))
);
create index if not exists bookings_date_idx on public.bookings (date);
create index if not exists bookings_ref_idx on public.bookings (ref_by);

-- Администраторы: только эти e-mail видят и меняют брони
create table if not exists public.admins (email text primary key);

alter table public.bookings enable row level security;
alter table public.admins   enable row level security;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where email = auth.jwt() ->> 'email');
$$;

drop policy if exists "guest can create booking" on public.bookings;
-- Гостевые заявки создаёт submit_booking после проверки цены и доступности.

drop policy if exists "admin full access" on public.bookings;
create policy "admin full access" on public.bookings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admin reads admins" on public.admins;
create policy "admin reads admins" on public.admins
  for select to authenticated using (public.is_admin());

-- Гость узнаёт статусы только своих броней (по секретным id, сохранённым на телефоне)
create or replace function public.booking_statuses(ids text[])
returns table (id text, status text)
language sql stable security definer set search_path = public as $$
  select b.id, b.status from bookings b where b.id = any(ids) limit 200;
$$;

-- Гость отменяет свою бронь
create or replace function public.cancel_booking(bid text) returns void
language sql security definer set search_path = public as $$
  update bookings set status = 'cancelled' where id = bid and status in ('new','confirmed');
$$;

-- Сколько друзей отдохнуло по коду приглашения (только число, без личных данных)
create or replace function public.ref_rewards(code text) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from bookings where ref_by = code and status = 'done';
$$;

-- Занятые даты объекта (без имён и телефонов)
create or replace function public.busy_dates(pid text) returns setof date
language sql stable security definer set search_path = public as $$
  select distinct date from bookings where place_id = pid and status <> 'cancelled' and date >= current_date;
$$;

revoke all on function public.booking_statuses(text[]), public.cancel_booking(text), public.ref_rewards(text), public.busy_dates(text) from public;
grant execute on function public.booking_statuses(text[]), public.cancel_booking(text), public.ref_rewards(text), public.busy_dates(text) to anon, authenticated;
grant execute on function public.is_admin() to authenticated;

-- Права на таблицы (что именно разрешено — решают политики RLS выше)
grant select, update, delete on public.bookings to authenticated;
grant select on public.admins to authenticated;
-- Объекты на карте и фото объектов. Выполнить после supabase.sql.
create table if not exists public.places (
  id          text primary key check (id ~ '^[a-z0-9_-]{2,40}$'),
  cat         text not null check (cat in ('house','gazebo','banya','activity','service')),
  name        text not null check (length(name) between 1 and 80),
  img         text check (length(img) <= 500),
  icon        text check (length(icon) <= 500),
  price       int check (price >= 0),
  unit        text check (length(unit) <= 60),
  bookable    text check (bookable in ('stay','day','event')),
  lat         double precision not null check (lat between -90 and 90),
  lng         double precision not null check (lng between -180 and 180),
  descr       text check (length(descr) <= 2000),
  facts       text[] not null default '{}',
  sort        int not null default 0,
  active      boolean not null default true,
  updated_at  timestamptz not null default now()
);
alter table public.places enable row level security;

drop policy if exists "everyone reads places" on public.places;
create policy "everyone reads places" on public.places
  for select to anon, authenticated using (active or public.is_admin());

drop policy if exists "admin edits places" on public.places;
create policy "admin edits places" on public.places
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

grant select on public.places to anon, authenticated;
grant insert, update, delete on public.places to authenticated;

-- Публичная папка для фото объектов; загружать может только администратор
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('places', 'places', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "admin uploads place photos" on storage.objects;
create policy "admin uploads place photos" on storage.objects
  for insert to authenticated with check (bucket_id = 'places' and public.is_admin());

drop policy if exists "admin changes place photos" on storage.objects;
create policy "admin changes place photos" on storage.objects
  for update to authenticated using (bucket_id = 'places' and public.is_admin());

drop policy if exists "admin deletes place photos" on storage.objects;
create policy "admin deletes place photos" on storage.objects
  for delete to authenticated using (bucket_id = 'places' and public.is_admin());

-- Начальные объекты
insert into public.places (id, cat, name, img, icon, price, unit, bookable, lat, lng, descr, facts, sort, active) values
  ('house1', 'house', 'Домик «Сосна»', 'img/house.jpg', 'img/cut/house.png', 6000, 'сутки (11:00–10:00)', 'stay', 61.6671, 50.9897, 'Домик с панорамным окном на лес. Ванная комната, раскладной диван, обеденная зона, мангальная зона, садовая мебель, парковка на 2–3 машины.', array['до 4 взрослых (макс. 8, +500 ₽ за каждого сверх 4)','2 спальных места','Уголь и розжиг — за доплату']::text[], 0, true),
  ('house2', 'house', 'Домик «Ель»', 'img/house.jpg', 'img/cut/house.png', 6000, 'сутки (11:00–10:00)', 'stay', 61.6675, 50.9921, 'Уютный домик в сосновом лесу с панорамным окном и мангальной зоной.', array['до 4 взрослых (макс. 8)','2 спальных места','Парковка рядом']::text[], 1, true),
  ('house3', 'house', 'Домик «Кедр»', 'img/house.jpg', 'img/cut/house.png', 6000, 'сутки (11:00–10:00)', 'stay', 61.6668, 50.9941, 'Тихий домик на краю парка — только зелень, тишина и лёгкий ветерок.', array['до 4 взрослых (макс. 8)','2 спальных места','Можно с собакой (+500 ₽)']::text[], 2, true),
  ('gaz12', 'gazebo', 'Беседка на 12 человек', 'img/gazebo12_big.jpg', 'img/cut/gazebo.png', 5000, 'день (11:00–20:00)', 'day', 61.6659, 50.9902, 'Просторная беседка для компании 12+ человек: мангал, удобная мебель, парковка. Подходит для семейных праздников, корпоративов и встреч с друзьями.', array['до 12+ гостей','Мангал','Парковка']::text[], 3, true),
  ('gaz4a', 'gazebo', 'Беседка на 4 человека', 'img/gazebo4.jpg', 'img/cut/gazebo.png', 3500, 'день (11:00–20:00)', 'day', 61.6655, 50.9921, 'Камерная беседка для небольшой компании в сосновом лесу.', array['до 4 гостей','Мангал','Тишина и приватность']::text[], 4, true),
  ('gaz4b', 'gazebo', 'Беседка на 4 человека (у поляны)', 'img/gazebo4.jpg', 'img/cut/gazebo.png', 3500, 'день (11:00–20:00)', 'day', 61.6651, 50.9895, 'Беседка рядом с живописной поляной и сценой.', array['до 4 гостей','Мангал','Рядом сцена']::text[], 5, true),
  ('banya', 'banya', 'Баня Яг-Морта', 'img/banya.jpg', 'img/cut/banya.png', 5000, '3 часа', 'day', 61.6662, 50.9937, 'Лесная баня с природным фасадом из необработанного бревна. Парьтесь с берёзовым веником, а потом отдыхайте в домике среди сосен.', array['Берёзовые веники','Можно вместе с арендой домика','По предварительной записи']::text[], 6, true),
  ('brides', 'activity', 'Поляна невест', 'img/brides.jpg', null, 5000, 'аренда', 'day', 61.6648, 50.993, 'Фотогеничная поляна для свадебных и тематических фотосессий и выездных церемоний.', array['Фотозона','Выездные регистрации']::text[], 7, true),
  ('stage', 'activity', 'Сцена на поляне', 'img/stage.jpg', null, 0, 'по согласованию', 'day', 61.6646, 50.9908, 'Сцена на живописной поляне для концертов, праздников и мероприятий.', array['Бесплатно','Мероприятия под ключ']::text[], 8, true),
  ('trail', 'activity', 'Тропа Яг-Морта', 'img/trail.jpg', null, 1500, 'человек', 'event', 61.668, 50.991, 'Прогулка по лесной тропе с историями о Яг-Морте — лесном великане из коми-легенд.', array['Рейтинг 5,0','Для детей и взрослых']::text[], 9, true),
  ('rent', 'service', 'Прокат', 'img/bike.jpg', 'img/cut/bike.svg', 300, 'от', 'event', 61.6663, 50.9886, 'Прокат велосипедов (500 ₽) и наборов для бадминтона (300 ₽).', array['Велосипед — 500 ₽','Бадминтон — 300 ₽']::text[], 10, true),
  ('parking', 'service', 'Парковка', 'img/cover.jpg', 'img/cut/parking.svg', null, null, null, 61.668126, 50.991515, 'Бесплатная парковка для гостей парка. У домиков есть свои места на 2–3 машины.', array['Бесплатно','Рядом со входом']::text[], 11, true),
  ('entrance', 'service', 'Вход в парк', 'img/cover.jpg', 'img/cut/entrance.svg', null, null, null, 61.66795, 50.99118, 'Главный вход в парк «Яг-Морт». Отсюда начинаются тропинки к домикам, беседкам и бане. Администратор на территории с 9:00 до 21:00.', array['Администратор 9:00–21:00','Звонок: 717-006']::text[], 12, true)
on conflict (id) do nothing;

-- События, программы и акции хранятся в таблице places (id «ev-…», первая строка facts = '__event__'),
-- поэтому отдельная таблица и новые права не нужны.

-- Обновление бронирования. В существующем проекте можно повторно выполнить весь файл.
-- Старые брони сохраняются, включая занятые даты с несколькими заявками.
create schema if not exists booking_private;
revoke all on schema booking_private from public, anon, authenticated;

create table if not exists booking_private.members (
  phone text primary key,
  secret uuid not null unique,
  code text not null unique
);
create table if not exists booking_private.member_bookings (
  booking_id text primary key references public.bookings(id) on delete cascade,
  member_phone text not null references booking_private.members(phone)
);
-- Вместимость групповой активности на день. NULL (нет записи) = по предварительной записи без квоты.
create table if not exists booking_private.capacities (
  activity_id text primary key,
  seats integer not null check (seats > 0)
);

create or replace function public.register_member(member_phone text, secret uuid, proof text[])
returns text language plpgsql security definer set search_path = pg_catalog as $$
declare
  digits text := regexp_replace(member_phone, '[^0-9]', '', 'g');
  m booking_private.members;
  h int := 0;
  code36 text := '';
  i int;
begin
  if digits is null or digits !~ '^7[0-9]{10}$' or secret is null then raise exception 'INVALID_BOOKING'; end if;
  perform pg_advisory_xact_lock(hashtextextended('phone:' || digits, 0));
  select * into m from booking_private.members where phone = digits;
  if found then
    if m.secret <> secret then raise exception 'MEMBER_PROOF'; end if;
    return m.code;
  end if;
  -- Для переноса действующей карты нужны секретные номера прежних броней с этого телефона.
  if exists (select from public.bookings b where regexp_replace(b.phone,'[^0-9]','','g') = digits and b.loyalty_code is not null)
    and not exists (select from public.bookings b where b.id = any(proof) and b.loyalty_code is not null
      and regexp_replace(b.phone,'[^0-9]','','g') = digits) then raise exception 'MEMBER_PROOF'; end if;
  for i in 1..length(digits) loop h := (h * 31 + ascii(substr(digits,i,1))) % 1679616; end loop;
  for i in 1..4 loop
    code36 := substr('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ',h % 36 + 1,1) || code36;
    h := h / 36;
  end loop;
  m.code := 'YAG-' || code36;
  if exists (select from booking_private.members x where x.code = m.code) then
    m.code := 'YAG-' || upper(left(gen_random_uuid()::text,8));
  end if;
  insert into booking_private.members values (digits, secret, m.code);
  insert into booking_private.member_bookings
    select b.id, digits from public.bookings b where b.id = any(proof)
      and regexp_replace(b.phone,'[^0-9]','','g') = digits on conflict do nothing;
  return m.code;
end $$;

-- Триггер также защищает от конфликта при восстановлении отменённой заявки администратором.
create or replace function booking_private.check_slot() returns trigger
language plpgsql security definer set search_path = pg_catalog as $$
declare
  activity text := coalesce(new.place_id, new.svc_id);
  exclusive_place boolean;
  capacity int;
  used bigint;
begin
  if new.status = 'cancelled' then return new; end if;
  if tg_op = 'UPDATE' then
    if old.status <> 'cancelled' and (old.place_id,old.svc_id,old.date,old.guests)
      is not distinct from (new.place_id,new.svc_id,new.date,new.guests) then return new; end if;
  end if;
  select new.place_id is not null and p.bookable in ('stay','day') into exclusive_place
    from public.places p where p.id = new.place_id;
  perform pg_advisory_xact_lock(hashtextextended('slot:' || activity || ':' || (new.date - date '2000-01-01')::text, 0));
  if exclusive_place then
    if exists (select from public.bookings b where b.place_id = new.place_id and b.date = new.date
      and b.status <> 'cancelled' and b.id <> new.id) then raise exception 'SLOT_FULL'; end if;
  else
    select seats into capacity from booking_private.capacities where activity_id = activity;
    if found then
      select coalesce(sum(b.guests),0) into used from public.bookings b where coalesce(b.place_id,b.svc_id) = activity
        and b.date = new.date and b.status <> 'cancelled' and b.id <> new.id;
      if used + new.guests > capacity then raise exception 'SLOT_FULL'; end if;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists booking_slot on public.bookings;
create trigger booking_slot before insert or update on public.bookings for each row execute function booking_private.check_slot();

create or replace function public.submit_booking(draft jsonb, options jsonb, expected integer, secret uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  b public.bookings := jsonb_populate_record(null::public.bookings,draft);
  prior public.bookings;
  p public.places;
  m booking_private.members;
  digits text := regexp_replace(b.phone,'[^0-9]','','g');
  balance bigint := 0;
  visits int := 0;
  gifts int := 0;
  hist record;
  referral text := options->>'referral';
begin
  if b.id is null or b.id !~ '^[A-Za-z0-9]{16,64}$' or digits is null or digits !~ '^7[0-9]{10}$'
    or num_nonnulls(b.place_id,b.svc_id) <> 1 or b.date is null or b.guests is null or b.guests not between 1 and 30
    then raise exception 'INVALID_BOOKING'; end if;
  perform pg_advisory_xact_lock(hashtextextended('phone:' || digits, 0));
  select * into prior from public.bookings where id = b.id;
  if found then
    if prior.phone <> b.phone or (prior.place_id,prior.svc_id,prior.date,prior.guests,prior.name,prior.comment,prior.pet,prior.late)
      is distinct from (b.place_id,b.svc_id,b.date,b.guests,b.name,b.comment,b.pet,b.late) then raise exception 'INVALID_BOOKING'; end if;
    return jsonb_build_object('saved',true,'booking',to_jsonb(prior));
  end if;
  if b.date < (now() at time zone 'Europe/Moscow')::date then raise exception 'INVALID_BOOKING'; end if;
  if secret is not null then
    select * into m from booking_private.members x where x.secret = submit_booking.secret for update;
    if not found then raise exception 'MEMBER_PROOF'; end if;
    balance := 300 + 500 * public.ref_rewards(m.code);
    for hist in select t.* from public.bookings t join booking_private.member_bookings mb on mb.booking_id = t.id
      where mb.member_phone = m.phone and t.status <> 'cancelled' order by t.date,t.created_at,t.id loop
      balance := balance - hist.coins_spent;
      gifts := gifts + hist.gift::int;
      if hist.status = 'done' then
        balance := balance + round(hist.total * (case when visits >= 5 then .10 when visits >= 2 then .07 else .05 end)
          * (case when extract(isodow from hist.date) between 1 and 4 then 2 else 1 end));
        if hist.place_id is not null then visits := visits + 1; end if;
      end if;
    end loop;
  end if;
  select * into p from public.places where id = coalesce(b.place_id,'ev-' || b.svc_id) for share;
  if not found or not p.active then raise exception 'INVALID_BOOKING'; end if;
  b.item_name := p.name;
  b.base := coalesce(p.price,0);
  if b.place_id is not null then
    if p.bookable is null or (p.cat = 'house' and b.guests > 8)
      or (p.cat = 'gazebo' and p.id <> 'gaz12' and b.guests > 4) then raise exception 'INVALID_BOOKING'; end if;
    if p.cat = 'house' then
      b.base := b.base + greatest(0,b.guests-4)*500 + (case when b.pet then 500 else 0 end)
        + (case when b.late and visits < 2 then 300 else 0 end);
    elsif p.bookable = 'event' then b.base := b.base * b.guests;
    end if;
  else
    if p.facts[1] is distinct from '__event__' or p.facts[5] = 'deleted' or coalesce(p.facts[6],'1') <> '1'
      then raise exception 'INVALID_BOOKING'; end if;
    if coalesce(p.facts[2],'') not in ('Акция','Программа') then b.base := b.base * b.guests; end if;
  end if;
  b.created_at := now();
  b.status := 'new';
  b.loyalty_code := m.code;
  b.gift := coalesce((options->>'gift')::boolean and b.place_id like 'gaz4%' and visits / 5 > gifts,false);
  b.total := case when b.gift then 0 else b.base end;
  b.ref_by := null;
  b.ref_discount := 0;
  if referral is not null and b.total > 0 and referral is distinct from m.code and (
    exists (select from booking_private.members x where x.code = referral and x.phone <> digits)
    or exists (select from public.bookings t where t.loyalty_code = referral and t.status = 'done'
      and regexp_replace(t.phone,'[^0-9]','','g') <> digits))
    and not exists (select from public.bookings t where t.status <> 'cancelled' and
      (regexp_replace(t.phone,'[^0-9]','','g') = digits or (m.code is not null and t.loyalty_code = m.code))) then
    b.ref_by := referral;
    b.ref_discount := least(500,b.total);
    b.total := b.total - b.ref_discount;
  end if;
  b.coins_spent := case when (options->>'coins')::boolean then least(greatest(0,balance),floor(b.total * .3)) else 0 end;
  b.total := b.total - b.coins_spent;
  if b.total is distinct from expected then return jsonb_build_object('saved',false,'total',b.total); end if;
  insert into public.bookings select b.*;
  if m.phone is not null then insert into booking_private.member_bookings values (b.id,m.phone); end if;
  return jsonb_build_object('saved',true,'booking',to_jsonb(b));
end $$;

-- Встроенные опубликованные услуги. Настройки, изменённые администратором, имеют приоритет.
insert into public.places (id,name,price,cat,lat,lng,facts,sort,img,descr)
select 'ev-' || v.id,v.name,v.price,'activity',0,0,array['__event__',v.tag,v.old_price,'','','1'],v.sort,v.img,v.descr
from (values
  ('holidays','Каникулы в лесу',6000,'Программа','',-5,'img/vk-holidays.webp','С 2 по 8 января приглашаем семьи с детьми в тёплый домик среди заснеженных сосен. Стоимость — от 6 000 ₽ в сутки за домик.

Что входит в проживание
• Домик в лесу рядом с баней.
• Санки для зимних прогулок.
• Проектор с мультфильмами для вечернего киносеанса.
• Чайный набор, чтобы согреться после прогулки.

Выберите дату со 2 по 8 января и укажите, сколько взрослых и детей приедет. Администратор поможет подобрать домик. На каникулы лучше бронировать заранее.'),
  ('bath-pair','Банный вечер вдвоём',8500,'Программа','',-4,'img/vk-bath-pair.webp','Только с понедельника по четверг. Вечер для двоих, можно приехать с ребёнком.

Что входит в стоимость
• Тёплый домик на вечер.
• Баня на 2,5–3 часа. Протопим к вашему приезду, дрова включены.
• Веник на выбор — берёзовый «Лёгкий пар» или дубовый «Крепкий жар».
• Свеча «Дыхание хвои».
• Травяной чай и мёд.

После парилки вас ждут чай и свеча в домике. Выберите дату и отправьте заявку. Подтвердим бронь по телефону или в сообщениях ВК.

Предоплата 50%, остаток — при заезде.'),
  ('corporate','Корпоративный вечер в Яг-Морте',12000,'Программа','',-3,'img/vk-corporate.webp','Вечер в парке для вашей команды. Укажите число участников и пожелания к программе.'),
  ('quiet-day','Тихий день в Яг-Морте',7000,'Акция','9900',-2,'img/vk-quiet-day.webp','7 000 ₽ за заезд. По отдельности услуги стоят 9 900 ₽.

Что входит в стоимость
• Тёплый домик с видом на сосны на сутки. Комфортно до 4 гостей.
• Баня на 3 часа. Протопим к приезду, дрова включены.
• Берёзовый веник «Лёгкий пар», который можно забрать с собой.
• Набор «Лесные травы» — травяной сбор, мёд и две кружки.
• Велосипед или лыжи для прогулки без доплаты.

Веник и чай уже будут в домике. Инвентарь выдаст администратор при заезде. Уточните наличие при бронировании и верните комплект после прогулки.

Предоплата 50%. Отмена по договорённости.'),
  ('birthday','День рождения в лесу',12000,'Программа','',-1,'img/vk-birthday.webp','Отметьте день рождения среди сосен в Яг-Морте. Мы украсим стол, подготовим домик и баню. Вам останется приехать с близкими.

Что входит в пакет
• Тёплый домик на сутки.
• Баня на 3 часа, чтобы согреться после прогулки.
• Праздничный стол с гирляндой, шариками и открыткой.

Торт можно привезти с собой или заказать у нас за дополнительную плату.

Праздник можно устроить круглый год. С января по март в заснеженном лесу особенно уютно. На эти месяцы лучше бронировать заранее.'),
  ('knight','«Рыцарский день»',2000,'Событие','',0,'img/knight.jpg','Тематический день в парке: рыцарские испытания и игры для всей семьи.'),
  ('trail','Тропа Яг-Морта',1500,'Прогулка','',1,'img/trail.jpg','Лесная тропа с легендами о Яг-Морте. Рейтинг 5,0.'),
  ('quest','Командный Хогвардс-квест',1200,'Квест','1500',2,'img/quest.jpg','Командный квест в волшебной тематике для детей и взрослых.'),
  ('disco','Пикник в лесу: детская дискотека',500,'Дети','',3,'img/disco.jpg','Танцы, игры и пикник на свежем воздухе.'),
  ('bike','Прокат велосипеда',500,'Прокат','',4,'img/bike.jpg','Покатайтесь по лесным дорожкам парка.'),
  ('badm','Прокат бадминтона',300,'Прокат','',5,'img/badminton.jpg','Ракетки и воланы для игры на поляне.'),
  ('events','Тематические мероприятия',null,'Событие','',6,'img/events.jpg','Праздники в парке — следите за анонсами в группе.')
) v(id,name,price,tag,old_price,sort,img,descr) on conflict (id) do nothing;

revoke all on public.bookings from public, anon, authenticated;
grant select, update, delete on public.bookings to authenticated;
revoke all on function public.register_member(text,uuid,text[]),public.submit_booking(jsonb,jsonb,integer,uuid) from public;
grant execute on function public.register_member(text,uuid,text[]),public.submit_booking(jsonb,jsonb,integer,uuid) to anon,authenticated;
commit;
