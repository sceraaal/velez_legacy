-- Migrazione 16 – Clienti non presentati e blocco automatico
--
-- Cosa fa:
-- 1. In "bookings" la colonna no_show_at: quando Nicolas ha segnato che il
--    cliente non si è presentato (vuota = tutto normale).
-- 2. In "customers" e "walk_in_customers" la colonna no_shows_reset_at:
--    quando Nicolas ha sbloccato il cliente l'ultima volta. Gli appuntamenti
--    saltati segnati PRIMA di questo momento non contano più.
-- 3. Due funzioni interne: count_no_shows (quanti appuntamenti saltati
--    contano) e is_customer_blocked (true dal secondo in poi).
--    Il blocco NON è salvato da nessuna parte: si ricalcola ogni volta dal
--    conteggio. Così conteggio e blocco non possono mai trovarsi in disaccordo
--    (per esempio quando Nicolas annulla un "non presentato" segnato per errore).
-- 4. Funzioni per lo staff: staff_mark_no_show, staff_unmark_no_show,
--    staff_unblock_customer.
-- 5. am_i_blocked(): il sito chiede "chi ha fatto l'accesso è bloccato?" per
--    mostrare il messaggio prima ancora di premere Conferma.
-- 6. create_booking rifiuta i clienti bloccati. Spostare e disdire gli
--    appuntamenti già presi resta possibile (scelta di Simona, 2026-12-06).
-- 7. get_agenda, get_customers e get_customer_history restituiscono anche
--    i dati sui "non presentati".
--
-- Nessuna email parte: il trigger delle email (migrazione 14) guarda solo
-- status e starts_at, non no_show_at.
--
-- Come si usa: copia TUTTO il file nell'SQL Editor di Supabase e premi Run
-- UNA volta sola, dopo la migrazione 15.


-- ============================================================
-- 1. e 2. Le colonne
-- ============================================================

alter table public.bookings add column no_show_at timestamptz;
alter table public.customers add column no_shows_reset_at timestamptz;
alter table public.walk_in_customers add column no_shows_reset_at timestamptz;

comment on column public.bookings.no_show_at is
  'Quando Nicolas ha segnato che il cliente non si è presentato. Vuoto = presentato (o non ancora segnato).';
comment on column public.customers.no_shows_reset_at is
  'Ultimo sblocco da parte di Nicolas: i "non presentato" segnati prima non contano più.';
comment on column public.walk_in_customers.no_shows_reset_at is
  'Ultimo sblocco da parte di Nicolas: i "non presentato" segnati prima non contano più.';


-- ============================================================
-- 3. Il conteggio e il blocco (funzioni interne)
-- ============================================================

-- Quanti appuntamenti saltati contano per un cliente (con o senza account:
-- gli id non si ripetono tra le due tabelle). Contano quelli segnati dopo
-- l'ultimo sblocco.
create function public.count_no_shows(p_customer_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from public.bookings b
  where (b.customer_id = p_customer_id or b.walk_in_customer_id = p_customer_id)
    and b.status = 'confirmed'
    and b.no_show_at is not null
    and b.no_show_at > coalesce(
      (select c.no_shows_reset_at from public.customers c where c.id = p_customer_id),
      (select w.no_shows_reset_at from public.walk_in_customers w where w.id = p_customer_id),
      '-infinity'::timestamptz
    );
$$;

-- La regola: dal SECONDO appuntamento saltato il cliente è bloccato.
-- Se Nicolas cambia idea (es. dal terzo), si cambia solo il 2 qui sotto.
create function public.is_customer_blocked(p_customer_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.count_no_shows(p_customer_id) >= 2;
$$;

-- Le usano solo le altre funzioni, non il sito
revoke execute on function public.count_no_shows(uuid) from public, anon, authenticated;
revoke execute on function public.is_customer_blocked(uuid) from public, anon, authenticated;


-- ============================================================
-- 4. Le funzioni di Nicolas
-- ============================================================

-- Segna "non presentato". Solo appuntamenti confermati e già iniziati.
-- Restituisce true se, con questo, il cliente è bloccato.
create function public.staff_mark_no_show(p_booking_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_customer uuid;
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  update public.bookings b
  set no_show_at = now()
  where b.id = p_booking_id
    and b.status = 'confirmed'
    and b.no_show_at is null
    and b.starts_at <= now()
  returning coalesce(b.customer_id, b.walk_in_customer_id) into v_customer;

  if not found then
    raise exception 'Si può segnare solo un appuntamento già iniziato e non ancora segnato.';
  end if;

  -- Le prenotazioni vecchie della prova non hanno un cliente collegato
  if v_customer is null then
    return false;
  end if;
  return public.is_customer_blocked(v_customer);
end;
$$;


-- Toglie il segno (per un errore). Se il cliente scende sotto i 2 appuntamenti
-- saltati si sblocca da solo, perché il blocco si ricalcola dal conteggio.
create function public.staff_unmark_no_show(p_booking_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  update public.bookings
  set no_show_at = null
  where id = p_booking_id and no_show_at is not null;

  if not found then
    raise exception 'Appuntamento non trovato o non segnato.';
  end if;
end;
$$;


-- Sblocca un cliente: il conteggio riparte da zero (scelta di Simona,
-- 2026-12-06). p_kind = 'account' oppure 'walk_in', come in get_customers.
create function public.staff_unblock_customer(p_kind text, p_customer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  if p_kind = 'account' then
    update public.customers set no_shows_reset_at = now() where id = p_customer_id;
  elsif p_kind = 'walk_in' then
    update public.walk_in_customers set no_shows_reset_at = now() where id = p_customer_id;
  end if;

  if not found then
    raise exception 'Cliente non trovato.';
  end if;
end;
$$;


-- ============================================================
-- 5. Il cliente: "sono bloccato?"
-- ============================================================

-- Risponde solo per chi ha fatto l'accesso (auth.uid()): nessuno può
-- chiedere di un altro cliente.
create function public.am_i_blocked()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.is_customer_blocked(auth.uid()), false);
$$;


-- ============================================================
-- 6. create_booking rifiuta i clienti bloccati
-- ============================================================

-- Stessa funzione della migrazione 7 ("create or replace" la sostituisce),
-- con in più il controllo del blocco. I permessi restano quelli di prima.
create or replace function public.create_booking(
  p_service_ids text[],
  p_starts_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_customer_id uuid := auth.uid();
  v_first_name text;
  v_ids text[];
  v_found integer;
  v_total_minutes integer;
  v_total_price numeric;
  v_has_from_price boolean;
  v_ends_at timestamptz;
  v_booking_id uuid;
begin
  -- Il cliente: deve aver fatto il login e avere un profilo
  if v_customer_id is null then
    raise exception 'Per prenotare deve accedere al Suo account.';
  end if;

  select c.first_name into v_first_name
  from public.customers c
  where c.id = v_customer_id;

  if v_first_name is null then
    raise exception 'Questo account non può prenotare. Acceda con un account cliente.';
  end if;

  -- NOVITÀ: due appuntamenti saltati = niente prenotazioni online
  if public.is_customer_blocked(v_customer_id) then
    raise exception 'Al momento non è possibile prenotare online. Per un appuntamento contatti il salone.';
  end if;

  -- Servizi: almeno uno, tutti esistenti e attivi
  select array_agg(distinct x) into v_ids
  from unnest(p_service_ids) as x;

  if v_ids is null then
    raise exception 'Scelga almeno un servizio.';
  end if;

  select count(*), sum(s.duration_minutes), sum(s.price), bool_or(s.from_price)
    into v_found, v_total_minutes, v_total_price, v_has_from_price
  from public.services s
  where s.id = any (v_ids) and s.is_active;

  if v_found <> cardinality(v_ids) then
    raise exception 'Uno dei servizi scelti non è disponibile.';
  end if;

  -- Orario: durata arrotondata alla mezz'ora (50 → 60) e regole in comune
  v_ends_at := public.check_booking_slot(p_starts_at, (ceil(v_total_minutes / 30.0) * 30)::integer);

  begin
    insert into public.bookings (starts_at, ends_at, customer_id)
    values (p_starts_at, v_ends_at, v_customer_id)
    returning id into v_booking_id;
  exception when exclusion_violation then
    raise exception 'Questo orario non è più disponibile. La preghiamo di sceglierne un altro.';
  end;

  insert into public.booking_services (booking_id, service_id, price, duration_minutes)
  select v_booking_id, s.id, s.price, s.duration_minutes
  from public.services s
  where s.id = any (v_ids);

  return jsonb_build_object(
    'id', v_booking_id,
    'starts_at', p_starts_at,
    'ends_at', v_ends_at,
    'total_price', v_total_price,
    'from_price', v_has_from_price,
    'total_minutes', v_total_minutes,
    'first_name', v_first_name
  );
end;
$$;


-- ============================================================
-- 7. Agenda, elenco clienti e storico con i "non presentati"
-- ============================================================

-- Queste tre funzioni restituiscono colonne nuove: "create or replace" non
-- basta quando cambiano le colonne, quindi le togliamo e le ricreiamo.
-- I permessi si rimettono in fondo al file.
drop function public.get_agenda(timestamptz, timestamptz);
drop function public.get_customers(text);
drop function public.get_customer_history(text, uuid);


-- Come nella migrazione 13, più:
-- customer_kind / customer_id: chi è il cliente (serve per sbloccarlo)
-- no_show: segnato come non presentato
-- customer_blocked: il cliente è bloccato adesso
create function public.get_agenda(p_from timestamptz, p_to timestamptz)
returns table (
  id uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  first_name text,
  last_name text,
  phone text,
  email text,
  service_names text[],
  total_price numeric,
  from_price boolean,
  total_minutes integer,
  no_show boolean,
  customer_blocked boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  if p_from is null or p_to is null or p_to <= p_from or p_to - p_from > interval '40 days' then
    raise exception 'Intervallo di date non valido.';
  end if;

  return query
    select
      b.id,
      b.starts_at,
      b.ends_at,
      coalesce(c.first_name, w.first_name, b.first_name),
      coalesce(c.last_name, w.last_name, b.last_name),
      coalesce(c.phone, w.phone, b.phone),
      coalesce(u.email::text, b.email),
      array_agg(s.name order by sc.position, s.position),
      sum(bs.price),
      bool_or(s.from_price),
      sum(bs.duration_minutes)::integer,
      b.no_show_at is not null,
      coalesce(public.is_customer_blocked(coalesce(b.customer_id, b.walk_in_customer_id)), false)
    from public.bookings b
    left join public.customers c on c.id = b.customer_id
    left join auth.users u on u.id = b.customer_id
    left join public.walk_in_customers w on w.id = b.walk_in_customer_id
    join public.booking_services bs on bs.booking_id = b.id
    join public.services s on s.id = bs.service_id
    join public.service_categories sc on sc.id = s.category_id
    where b.status = 'confirmed'
      and b.starts_at >= p_from
      and b.starts_at < p_to
    group by b.id, c.id, u.id, w.id
    order by b.starts_at;
end;
$$;


-- Come nella migrazione 13, più:
-- no_shows: appuntamenti saltati che contano (dopo l'ultimo sblocco)
-- blocked: il cliente è bloccato
-- Le visite non contano più gli appuntamenti saltati.
create function public.get_customers(p_search text)
returns table (
  kind text,
  id uuid,
  first_name text,
  last_name text,
  phone text,
  email text,
  visits integer,
  last_visit timestamptz,
  next_visit timestamptz,
  no_shows integer,
  blocked boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_search text := '%' || coalesce(trim(p_search), '') || '%';
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  return query
    with people as (
      select 'account'::text as kind, c.id, c.first_name, c.last_name, c.phone, u.email::text as email
      from public.customers c
      join auth.users u on u.id = c.id
      union all
      select 'walk_in', w.id, w.first_name, w.last_name, w.phone, null
      from public.walk_in_customers w
    )
    select
      p.kind, p.id, p.first_name, p.last_name, p.phone, p.email,
      count(b.id) filter (where b.starts_at < now() and b.no_show_at is null)::integer,
      max(b.starts_at) filter (where b.starts_at < now() and b.no_show_at is null),
      min(b.starts_at) filter (where b.starts_at >= now()),
      public.count_no_shows(p.id),
      public.is_customer_blocked(p.id)
    from people p
    left join public.bookings b
      on b.status = 'confirmed'
     and (b.customer_id = p.id or b.walk_in_customer_id = p.id)
    where p.first_name || ' ' || p.last_name ilike v_search
       or p.last_name || ' ' || p.first_name ilike v_search
       or coalesce(p.phone, '') ilike v_search
    group by p.kind, p.id, p.first_name, p.last_name, p.phone, p.email
    order by p.last_name, p.first_name
    limit 300;
end;
$$;


-- Come nella migrazione 13, più no_show (segnato come non presentato).
create function public.get_customer_history(p_kind text, p_customer_id uuid)
returns table (
  id uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  service_names text[],
  total_price numeric,
  from_price boolean,
  source text,
  no_show boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  return query
    select
      b.id, b.starts_at, b.ends_at,
      array_agg(s.name order by sc.position, s.position),
      sum(bs.price),
      bool_or(s.from_price),
      b.source,
      b.no_show_at is not null
    from public.bookings b
    join public.booking_services bs on bs.booking_id = b.id
    join public.services s on s.id = bs.service_id
    join public.service_categories sc on sc.id = s.category_id
    where b.status = 'confirmed'
      and case p_kind
            when 'account' then b.customer_id = p_customer_id
            when 'walk_in' then b.walk_in_customer_id = p_customer_id
            else false
          end
    group by b.id
    order by b.starts_at desc;
end;
$$;


-- ============================================================
-- 8. Chi può chiamarle: solo chi ha fatto l'accesso
--    (e poi, dentro, solo lo staff; am_i_blocked risponde per sé)
-- ============================================================

revoke execute on function public.staff_mark_no_show(uuid) from public, anon;
revoke execute on function public.staff_unmark_no_show(uuid) from public, anon;
revoke execute on function public.staff_unblock_customer(text, uuid) from public, anon;
revoke execute on function public.am_i_blocked() from public, anon;
revoke execute on function public.get_agenda(timestamptz, timestamptz) from public, anon;
revoke execute on function public.get_customers(text) from public, anon;
revoke execute on function public.get_customer_history(text, uuid) from public, anon;

grant execute on function public.staff_mark_no_show(uuid) to authenticated;
grant execute on function public.staff_unmark_no_show(uuid) to authenticated;
grant execute on function public.staff_unblock_customer(text, uuid) to authenticated;
grant execute on function public.am_i_blocked() to authenticated;
grant execute on function public.get_agenda(timestamptz, timestamptz) to authenticated;
grant execute on function public.get_customers(text) to authenticated;
grant execute on function public.get_customer_history(text, uuid) to authenticated;
