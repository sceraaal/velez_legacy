-- ============================================================
-- FILE BASE DEL DATABASE – Velez Legacy Barber (2026-12-06)
-- ============================================================
--
-- Cos'è: la descrizione COMPLETA del database com'è oggi, in un file solo e
-- in ordine di argomento. Prende il posto delle migrazioni 1-16, che restano
-- da leggere (come un diario dei lavori) in supabase/archivio-migrazioni/.
-- Il database online è stato confrontato con questo file il 2026-12-06:
-- tabelle, regole, funzioni e permessi sono gli stessi.
--
-- Quando si usa: SOLO per creare il database da zero in un progetto Supabase
-- NUOVO e vuoto (per esempio se un giorno servisse rifare tutto). Sul database
-- online NON va lanciato: c'è già tutto. Se lo lanci per sbaglio su un
-- database che ha già le tabelle, si ferma subito senza toccare nulla
-- (controllo qui sotto).
--
-- Come si usa su un progetto nuovo:
--   1. Copia TUTTO il file nell'SQL Editor di Supabase e premi Run, una volta.
--   2. Lancia supabase/seed.sql (il listino).
--   3. Segui docs/database.md, "Rifare il database da zero": segreti nel
--      Vault, Edge Function, account di Nicolas in "staff", impostazioni di Auth.
--
-- Le modifiche future: un file NUOVO in supabase/migrations/ (migrazione 17,
-- 18, ...), mai cambiare questo file dopo averlo usato.
--
-- Indice
--   0. Controllo di sicurezza
--   1. Estensioni
--   2. Il listino
--   3. I clienti (con e senza account)
--   4. Il personale (Nicolas)
--   5. Le prenotazioni e i blocchi
--   6. Le regole sugli orari
--   7. I clienti non presentati (funzioni interne)
--   8. Le funzioni del cliente
--   9. Le funzioni di Nicolas (agenda, blocchi, clienti, non presentati)
--  10. Email e promemoria
--
-- Regole che valgono per tutto il file:
-- - RLS (Row Level Security) è accesa su ogni tabella: nessuno legge o scrive
--   finché una regola non lo permette. Solo il listino e il proprio profilo
--   hanno regole di lettura; tutto il resto passa dalle funzioni.
-- - "anon" = chi visita il sito senza accesso; "authenticated" = chi ha fatto
--   l'accesso (clienti e Nicolas). A loro togliamo tutti i permessi sulle
--   tabelle e ridiamo solo quelli che servono.
-- - Le funzioni sono quasi tutte "security definer": lavorano con i permessi
--   di chi le ha create, e controllano DENTRO chi le sta usando (auth.uid() per
--   il cliente, is_staff() per Nicolas). "set search_path = ''" è una
--   protezione standard per questo tipo di funzioni.
-- - PostgreSQL permette a tutti di eseguire una funzione nuova: sotto ognuna
--   togliamo questo permesso ("revoke ... from public") e lo ridiamo solo a
--   chi serve.


-- ============================================================
-- 0. Controllo di sicurezza: solo su un database vuoto
-- ============================================================

-- "begin" ... "commit" (in fondo al file) = tutto o niente: se una riga
-- qualsiasi dà errore, il database torna com'era prima, senza mezze tabelle.
begin;

-- Se la tabella delle prenotazioni esiste già, questo è il database online
-- (o uno già pronto): ci fermiamo, e per il "tutto o niente" qui sopra non
-- cambia nessuna riga.
do $$
begin
  if to_regclass('public.bookings') is not null then
    raise exception 'Questo database ha già le tabelle dell''app: il file base si lancia solo su un progetto Supabase nuovo e vuoto.';
  end if;
end;
$$;


-- ============================================================
-- 1. Estensioni
-- ============================================================

-- pg_net: permette al database di chiamare un indirizzo web (la Edge Function
-- che spedisce le email). pg_cron: l'orologio che lancia i promemoria.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;


-- ============================================================
-- 2. Il listino
-- ============================================================

-- Le sezioni del listino (Esperienze Luxury, Taglio, ...)
create table public.service_categories (
  id text primary key,                 -- es. 'taglio': un nome breve, leggibile
  name text not null,                  -- il titolo mostrato nel listino
  position smallint not null           -- l'ordine in cui compare (1 = prima)
);

-- I servizi, ognuno dentro una sezione
create table public.services (
  id text primary key,                 -- es. 'taglio-barber'
  category_id text not null
    references public.service_categories (id),  -- la sezione deve esistere
  name text not null,
  description text,                    -- cosa comprende (facoltativa)
  price numeric(6, 2) not null
    check (price >= 0),                -- niente prezzi negativi
  from_price boolean not null default false,    -- true = mostra "da €X" (servizi tecnici)
  duration_minutes smallint not null
    check (duration_minutes > 0),      -- la durata deve essere positiva
  position smallint not null,          -- l'ordine dentro la sezione
  is_active boolean not null default true       -- false = nascosto dal sito, ma non cancellato
);

alter table public.service_categories enable row level security;
alter table public.services enable row level security;

-- Il listino è pubblico, ma in SOLA LETTURA: tolti tutti i permessi, ridiamo
-- solo "select". Così un tentativo di modifica dal sito dà un errore chiaro.
-- Prezzi e nomi si cambiano dal pannello di Supabase (Table Editor).
revoke all on public.service_categories, public.services from anon, authenticated;
grant select on public.service_categories, public.services to anon, authenticated;

-- Regole RLS di lettura. Da ricordare: una regola "per tutti" va scritta
-- "to anon, authenticated", se no i clienti dentro il loro account non la vedono.
create policy "Il listino è pubblico: categorie"
  on public.service_categories
  for select
  to anon, authenticated
  using (true);

create policy "Il listino è pubblico: servizi attivi"
  on public.services
  for select
  to anon, authenticated
  using (is_active);


-- ============================================================
-- 3. I clienti
-- ============================================================

-- ---------- 3a. Clienti CON account ----------
-- Email e password le tiene Supabase Auth (auth.users, password cifrata).
-- Qui ci sono gli altri dati. L'email non la copiamo: resta in auth.users.
create table public.customers (
  -- Lo stesso codice dell'account. "on delete cascade": se l'account viene
  -- cancellato, si cancella anche il profilo.
  id uuid primary key references auth.users (id) on delete cascade,
  first_name text not null check (char_length(first_name) between 1 and 60),
  last_name text not null check (char_length(last_name) between 1 and 60),
  phone text not null check (char_length(phone) between 9 and 20),
  privacy_accepted_at timestamptz not null,       -- quando ha accettato l'informativa
  no_shows_reset_at timestamptz,                  -- ultimo sblocco da parte di Nicolas
  created_at timestamptz not null default now()
);

comment on column public.customers.no_shows_reset_at is
  'Ultimo sblocco da parte di Nicolas: i "non presentato" segnati prima non contano più.';

alter table public.customers enable row level security;

-- Il cliente legge SOLO il proprio profilo. "(select auth.uid())" è il modo
-- consigliato da Supabase: il database lo calcola una volta sola.
create policy "Il cliente legge il proprio profilo"
  on public.customers for select
  to authenticated
  using ((select auth.uid()) = id);

-- Dal sito nessuno aggiunge o cambia profili: li crea il trigger qui sotto.
revoke all on public.customers from anon, authenticated;
grant select on public.customers to authenticated;

-- ---------- 3b. Clienti SENZA account ----------
-- Quelli che Nicolas registra a mano (chi telefona o passa in salone).
create table public.walk_in_customers (
  id uuid primary key default gen_random_uuid(),
  first_name text not null check (char_length(first_name) between 1 and 60),
  last_name text not null check (char_length(last_name) between 1 and 60),
  phone text check (char_length(phone) between 9 and 20),  -- facoltativo
  no_shows_reset_at timestamptz,                  -- ultimo sblocco da parte di Nicolas
  created_at timestamptz not null default now()
);

comment on column public.walk_in_customers.no_shows_reset_at is
  'Ultimo sblocco da parte di Nicolas: i "non presentato" segnati prima non contano più.';

-- Chiusa al sito: si passa solo dalle funzioni di Nicolas
alter table public.walk_in_customers enable row level security;
revoke all on table public.walk_in_customers from anon, authenticated;

-- ---------- 3c. L'iniziale maiuscola ----------
-- "simona d'angelo" → "Simona D'Angelo". Mette la maiuscola solo dove manca:
-- "McDonald" resta "McDonald". Vale per ogni lettera all'inizio, dopo uno
-- spazio, un apostrofo o un trattino.
create function public.capitalize_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select string_agg(
    case
      when i = 1 or substr(p_name, i - 1, 1) in (' ', '''', '’', '-')
        then upper(substr(p_name, i, 1))
      else substr(p_name, i, 1)
    end,
    '' order by i
  )
  from generate_series(1, char_length(p_name)) as i;
$$;

-- La funzione dei trigger: sistema nome e cognome della riga che sta per
-- essere salvata ("new")
create function public.capitalize_customer_name()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.first_name := public.capitalize_name(new.first_name);
  new.last_name := public.capitalize_name(new.last_name);
  return new;
end;
$$;

-- Servono solo al database, non al sito
revoke execute on function public.capitalize_name(text) from public, anon, authenticated;
revoke execute on function public.capitalize_customer_name() from public, anon, authenticated;

create trigger customers_capitalize_name
  before insert or update of first_name, last_name on public.customers
  for each row execute function public.capitalize_customer_name();

create trigger walk_in_customers_capitalize_name
  before insert or update of first_name, last_name on public.walk_in_customers
  for each row execute function public.capitalize_customer_name();

-- ---------- 3d. Il profilo nasce con l'account ----------
-- Alla registrazione il sito manda nome, cognome, telefono e consenso insieme
-- a email e password (nei "metadati" dell'account). Questa funzione li legge,
-- li controlla e crea il profilo.
-- Senza metadati (account creato a mano dal pannello, come quello di Nicolas)
-- non crea nessun profilo e non blocca nulla. Con metadati non validi blocca
-- la registrazione: il sito fa gli stessi controlli prima (src/lib/customer.js).
create function public.create_customer_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_first_name text := trim(new.raw_user_meta_data ->> 'first_name');
  v_last_name text := trim(new.raw_user_meta_data ->> 'last_name');
  v_phone text := trim(new.raw_user_meta_data ->> 'phone');
  v_digits text;
begin
  if v_first_name is null then
    return new;
  end if;

  v_digits := regexp_replace(coalesce(v_phone, ''), '[^0-9]', '', 'g');

  if v_first_name = '' or coalesce(v_last_name, '') = ''
     or char_length(v_first_name) > 60 or char_length(v_last_name) > 60 then
    raise exception 'Nome o cognome non validi.';
  end if;
  if char_length(v_digits) not between 9 and 15
     or v_phone !~ '^\+?[0-9 ]+$' then
    raise exception 'Il numero di telefono non sembra valido.';
  end if;
  if new.raw_user_meta_data ->> 'privacy_accepted' is distinct from 'true' then
    raise exception 'Per registrarsi deve accettare l''informativa sulla privacy.';
  end if;

  insert into public.customers (id, first_name, last_name, phone, privacy_accepted_at)
  values (new.id, v_first_name, v_last_name, v_phone, now());

  return new;
end;
$$;

-- La usa solo il trigger: nessuno la può chiamare dal sito
revoke execute on function public.create_customer_profile() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.create_customer_profile();


-- ============================================================
-- 4. Il personale (Nicolas)
-- ============================================================

-- Gli account che sono del barbiere. Si riempie SOLO dall'SQL Editor (vedi
-- docs/database.md, "dare l'agenda a Nicolas"): dal sito nessuno si aggiunge.
create table public.staff (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.staff enable row level security;
revoke all on table public.staff from anon, authenticated;

-- Il controllo interno "chi ha fatto l'accesso è staff?". Lo usano tutte le
-- funzioni di Nicolas; il sito non la può chiamare.
create function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.staff s where s.user_id = auth.uid()
  );
$$;

revoke execute on function public.is_staff() from public, anon, authenticated;

-- La stessa domanda per il sito: dopo l'accesso decide se portare all'agenda.
-- Risponde solo true o false, e solo per chi ha fatto l'accesso.
create function public.am_i_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_staff();
$$;

revoke execute on function public.am_i_staff() from public, anon;
grant execute on function public.am_i_staff() to authenticated;


-- ============================================================
-- 5. Le prenotazioni e i blocchi
-- ============================================================

create table public.bookings (
  id uuid primary key default gen_random_uuid(),  -- codice unico generato dal database
  starts_at timestamptz not null,                 -- inizio
  ends_at timestamptz not null,                   -- fine, arrotondata alla mezz'ora

  -- Di chi è: un cliente con account OPPURE uno senza account (mai tutti e due)
  customer_id uuid references public.customers (id),
  walk_in_customer_id uuid references public.walk_in_customers (id),

  -- Dati scritti nella prenotazione: solo per le prenotazioni della prova
  -- (prima che esistessero gli account). Le nuove usano i due campi sopra.
  first_name text check (char_length(first_name) between 1 and 60),
  last_name text check (char_length(last_name) between 1 and 60),
  phone text check (char_length(phone) between 9 and 20),
  email text check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  privacy_accepted_at timestamptz,

  source text not null default 'online'           -- 'online' = dal sito, 'manual' = da Nicolas
    check (source in ('online', 'manual')),
  status text not null default 'confirmed'        -- una disdetta libera l'orario
    check (status in ('confirmed', 'cancelled')),
  cancelled_at timestamptz,                       -- quando è stata disdetta
  no_show_at timestamptz,                         -- quando Nicolas l'ha segnata "non presentato"
  reminder_24h_done_at timestamptz,               -- promemoria del giorno prima sbrigato
  reminder_2h_done_at timestamptz,                -- promemoria di 2 ore prima sbrigato
  created_at timestamptz not null default now(),

  check (ends_at > starts_at),

  -- Ogni prenotazione dice di chi è...
  constraint bookings_has_customer check (
    customer_id is not null
    or walk_in_customer_id is not null
    or (first_name is not null and last_name is not null)
  ),
  -- ...e non può essere di due clienti
  constraint bookings_one_customer check (num_nonnulls(customer_id, walk_in_customer_id) <= 1),

  -- Vincolo di esclusione: due prenotazioni confermate non possono
  -- sovrapporsi nel tempo. tstzrange(inizio, fine) è un "intervallo di tempo";
  -- && vuol dire "si sovrappone a". Anche con due clienti nello stesso istante,
  -- il database ne accetta uno solo.
  constraint bookings_no_overlap
    exclude using gist (tstzrange(starts_at, ends_at) with &&)
    where (status = 'confirmed')
);

comment on column public.bookings.reminder_24h_done_at is
  'Quando il promemoria del giorno prima è stato inviato (o saltato perché non serviva). Vuoto = ancora da fare.';
comment on column public.bookings.reminder_2h_done_at is
  'Quando il promemoria di 2 ore prima è stato inviato (o saltato perché non serviva). Vuoto = ancora da fare.';
comment on column public.bookings.no_show_at is
  'Quando Nicolas ha segnato che il cliente non si è presentato. Vuoto = presentato (o non ancora segnato).';

-- Indici: servono a trovare in fretta le prenotazioni di un cliente
create index bookings_customer_id_idx on public.bookings (customer_id);
create index bookings_walk_in_customer_id_idx on public.bookings (walk_in_customer_id);

-- I servizi di ogni prenotazione, con prezzo e durata del momento in cui è
-- stata fatta: se Nicolas cambia un prezzo, le prenotazioni vecchie restano giuste.
create table public.booking_services (
  booking_id uuid not null references public.bookings (id) on delete cascade,
  service_id text not null references public.services (id),
  price numeric(6, 2) not null,
  duration_minutes smallint not null,
  primary key (booking_id, service_id)
);

-- Ferie e impegni di Nicolas: in questi periodi non si prenota
create table public.blocked_periods (
  id bigint generated always as identity primary key,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text,                                    -- nota per Nicolas, mai mostrata ai clienti
  check (ends_at > starts_at)
);

-- Tabelle chiuse: dal sito si passa solo dalle funzioni
alter table public.bookings enable row level security;
alter table public.booking_services enable row level security;
alter table public.blocked_periods enable row level security;
revoke all on public.bookings, public.booking_services, public.blocked_periods
  from anon, authenticated;


-- ============================================================
-- 6. Le regole sugli orari
-- ============================================================

-- Gli orari occupati, per il calendario del sito: SOLO inizio e fine
-- (prenotazioni confermate e blocchi), nessun nome, telefono o email.
-- Al massimo 40 giorni per richiesta (il calendario ne usa 30).
-- È l'unica funzione che può usare anche chi non ha fatto l'accesso.
create function public.get_busy_periods(p_from timestamptz, p_to timestamptz)
returns table (busy_from timestamptz, busy_to timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  -- Limite: al massimo 40 giorni per richiesta (il calendario ne usa 30)
  if p_to <= p_from or p_to - p_from > interval '40 days' then
    raise exception 'Intervallo di date non valido.';
  end if;

  return query
    select b.starts_at, b.ends_at
    from public.bookings b
    where b.status = 'confirmed'
      and b.starts_at < p_to and b.ends_at > p_from
    union all
    select bp.starts_at, bp.ends_at
    from public.blocked_periods bp
    where bp.starts_at < p_to and bp.ends_at > p_from
    order by 1;
end;
$$;

revoke execute on function public.get_busy_periods(timestamptz, timestamptz) from public;
grant execute on function public.get_busy_periods(timestamptz, timestamptz) to anon, authenticated;

-- LE REGOLE SUGLI ORARI, IN UN POSTO SOLO. Riceve l'inizio e la durata (già
-- arrotondata alla mezz'ora) e controlla: martedì–sabato, inizio ogni
-- mezz'ora, 8:00–20:00 servizio compreso, almeno 1 ora e al massimo 30 giorni
-- prima, niente ferie o impegni di Nicolas. Se va bene restituisce la fine.
-- Le usano create_booking e reschedule_booking. Le sovrapposizioni le blocca
-- il vincolo bookings_no_overlap. Le stesse regole stanno anche nel sito, in
-- src/lib/availability.js: se Nicolas cambia gli orari, si cambiano tutti e due.
create function public.check_booking_slot(p_starts_at timestamptz, p_slot_minutes integer)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_local timestamp;
  v_ends_at timestamptz;
begin
  if p_starts_at is null then
    raise exception 'Scelga un orario.';
  end if;

  -- Tutto si ragiona in ora italiana
  v_local := p_starts_at at time zone 'Europe/Rome';
  v_ends_at := (v_local + make_interval(mins => p_slot_minutes)) at time zone 'Europe/Rome';

  -- Martedì (2) – sabato (6)
  if extract(isodow from v_local) not between 2 and 6 then
    raise exception 'Il salone è aperto da martedì a sabato.';
  end if;

  -- Inizio ogni 30 minuti: 8:00, 8:30, 9:00...
  if extract(minute from v_local) not in (0, 30) or extract(second from v_local) <> 0 then
    raise exception 'Gli appuntamenti iniziano ogni mezz''ora.';
  end if;

  -- Dalle 8:00 alle 20:00, servizio compreso
  if v_local::time < time '08:00'
     or v_local + make_interval(mins => p_slot_minutes) > v_local::date + time '20:00' then
    raise exception 'L''appuntamento deve stare tra le 8:00 e le 20:00.';
  end if;

  -- Almeno 1 ora prima, al massimo 30 giorni prima
  if p_starts_at < now() + interval '1 hour' then
    raise exception 'Si può prenotare fino a un''ora prima.';
  end if;
  if p_starts_at > now() + interval '30 days' then
    raise exception 'Si può prenotare al massimo 30 giorni prima.';
  end if;

  -- Ferie e impegni di Nicolas
  if exists (
    select 1 from public.blocked_periods bp
    where bp.starts_at < v_ends_at and bp.ends_at > p_starts_at
  ) then
    raise exception 'Questo orario non è disponibile. La preghiamo di sceglierne un altro.';
  end if;

  return v_ends_at;
end;
$$;

revoke execute on function public.check_booking_slot(timestamptz, integer) from public, anon, authenticated;


-- ============================================================
-- 7. I clienti non presentati (funzioni interne)
-- ============================================================

-- Quanti appuntamenti saltati contano per un cliente (con o senza account:
-- gli id non si ripetono tra le due tabelle). Contano quelli segnati dopo
-- l'ultimo sblocco. Il blocco NON è salvato da nessuna parte: si ricalcola
-- sempre da qui, così conteggio e blocco non sono mai in disaccordo.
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
-- Se Nicolas cambia idea (es. dal terzo), si cambia solo il 2.
create function public.is_customer_blocked(p_customer_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.count_no_shows(p_customer_id) >= 2;
$$;

revoke execute on function public.count_no_shows(uuid) from public, anon, authenticated;
revoke execute on function public.is_customer_blocked(uuid) from public, anon, authenticated;


-- ============================================================
-- 8. Le funzioni del cliente
-- ============================================================
-- Tutte prendono il cliente dal login (auth.uid()): nessuno può agire a nome
-- di un altro. Gli errori sono messaggi in italiano, con il Lei, pronti da
-- mostrare nel sito.

-- ---------- Prenotare ----------
-- Servizi e orario; il cliente dal login. Rifiuta chi non ha un profilo e
-- chi è bloccato. Durata e prezzo li prende dal database, non dal sito.
-- Restituisce il riepilogo per la schermata di conferma.
create function public.create_booking(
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

revoke execute on function public.create_booking(text[], timestamptz) from public, anon;
grant execute on function public.create_booking(text[], timestamptz) to authenticated;

-- ---------- Le mie prenotazioni ----------
-- Solo le prenotazioni CONFERMATE di chi ha fatto l'accesso, con servizi,
-- prezzo (quello del momento in cui ha prenotato) e durata.
-- Il sito le divide in "prossimi" e "passati".
create function public.get_my_bookings()
returns table (
  id uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  service_ids text[],
  service_names text[],
  total_price numeric,
  from_price boolean,
  total_minutes integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    b.id,
    b.starts_at,
    b.ends_at,
    array_agg(s.id order by s.position),
    array_agg(s.name order by s.position),
    sum(bs.price),
    bool_or(s.from_price),
    sum(bs.duration_minutes)::integer
  from public.bookings b
  join public.booking_services bs on bs.booking_id = b.id
  join public.services s on s.id = bs.service_id
  where b.customer_id = auth.uid()   -- solo le sue
    and b.status = 'confirmed'
  group by b.id
  order by b.starts_at;
$$;

revoke execute on function public.get_my_bookings() from public, anon;
grant execute on function public.get_my_bookings() to authenticated;

-- ---------- Disdire (fino a 1 ora prima) ----------
create function public.cancel_booking(p_booking_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_starts_at timestamptz;
begin
  -- "for update" blocca la riga finché non abbiamo finito: se il cliente
  -- preme due volte, la seconda aspetta la prima.
  select b.starts_at into v_starts_at
  from public.bookings b
  where b.id = p_booking_id
    and b.customer_id = auth.uid()
    and b.status = 'confirmed'
  for update;

  if v_starts_at is null then
    raise exception 'Appuntamento non trovato.';
  end if;
  if v_starts_at < now() + interval '1 hour' then
    raise exception 'Manca meno di un''ora: per disdire contatti il salone.';
  end if;

  update public.bookings
  set status = 'cancelled', cancelled_at = now()
  where id = p_booking_id;
end;
$$;

revoke execute on function public.cancel_booking(uuid) from public, anon;
grant execute on function public.cancel_booking(uuid) to authenticated;

-- ---------- Spostare (fino a 1 ora prima) ----------
-- Stessi servizi, nuovo orario. Si aggiorna la stessa riga: se il nuovo
-- orario non va bene non cambia nulla, e il cliente tiene il vecchio.
create function public.reschedule_booking(p_booking_id uuid, p_starts_at timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_starts_at timestamptz;
  v_total_minutes integer;
  v_ends_at timestamptz;
begin
  select b.starts_at into v_old_starts_at
  from public.bookings b
  where b.id = p_booking_id
    and b.customer_id = auth.uid()
    and b.status = 'confirmed'
  for update;

  if v_old_starts_at is null then
    raise exception 'Appuntamento non trovato.';
  end if;
  if v_old_starts_at < now() + interval '1 hour' then
    raise exception 'Manca meno di un''ora: per spostare l''appuntamento contatti il salone.';
  end if;

  -- La durata è quella dei servizi già prenotati
  select sum(bs.duration_minutes) into v_total_minutes
  from public.booking_services bs
  where bs.booking_id = p_booking_id;

  v_ends_at := public.check_booking_slot(p_starts_at, (ceil(v_total_minutes / 30.0) * 30)::integer);

  -- Il vincolo bookings_no_overlap confronta con le ALTRE prenotazioni:
  -- spostare di mezz'ora sopra il proprio vecchio orario va bene.
  begin
    update public.bookings
    set starts_at = p_starts_at, ends_at = v_ends_at
    where id = p_booking_id;
  exception when exclusion_violation then
    raise exception 'Questo orario non è più disponibile. La preghiamo di sceglierne un altro.';
  end;

  return jsonb_build_object('id', p_booking_id, 'starts_at', p_starts_at, 'ends_at', v_ends_at);
end;
$$;

revoke execute on function public.reschedule_booking(uuid, timestamptz) from public, anon;
grant execute on function public.reschedule_booking(uuid, timestamptz) to authenticated;

-- ---------- "Sono bloccato?" ----------
-- Il sito lo chiede per mostrare il messaggio prima ancora di premere
-- Conferma. Risponde solo per chi ha fatto l'accesso.
create function public.am_i_blocked()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.is_customer_blocked(auth.uid()), false);
$$;

revoke execute on function public.am_i_blocked() from public, anon;
grant execute on function public.am_i_blocked() to authenticated;


-- ============================================================
-- 9. Le funzioni di Nicolas
-- ============================================================
-- Tutte controllano per prima cosa is_staff(): a chiunque altro rispondono
-- "Pagina riservata.". Le tabelle restano chiuse: Nicolas legge i dati dei
-- clienti solo da qui, e ogni funzione decide esattamente cosa esce.

-- ---------- L'agenda ----------
-- Gli appuntamenti CONFERMATI che iniziano nel periodo (al massimo 40
-- giorni), con i dati del cliente (con account, senza account, o scritti
-- nella prenotazione per quelle della prova: coalesce = "il primo dei tre che
-- non è vuoto"), i servizi, se è "non presentato" e se il cliente è bloccato.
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

-- ---------- Ferie e impegni ----------
-- I blocchi non ancora finiti, dal più vicino
create function public.get_blocked_periods()
returns table (id bigint, starts_at timestamptz, ends_at timestamptz, reason text)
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
    select bp.id, bp.starts_at, bp.ends_at, bp.reason
    from public.blocked_periods bp
    where bp.ends_at > now()
    order by bp.starts_at;
end;
$$;

-- Salva un blocco. Se nel periodo c'è anche un solo appuntamento confermato,
-- si ferma e scrive chi è prenotato ("17/11 ore 09:00 Mario Rossi"): Nicolas
-- li avvisa, li disdice e poi blocca di nuovo.
create function public.add_blocked_period(p_starts_at timestamptz, p_ends_at timestamptz, p_reason text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text := nullif(trim(p_reason), '');
  v_conflicts text;
  v_id bigint;
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  if p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at then
    raise exception 'La fine deve venire dopo l''inizio.';
  end if;
  if p_ends_at <= now() then
    raise exception 'Questo periodo è già passato.';
  end if;
  if p_ends_at - p_starts_at > interval '366 days' then
    raise exception 'Un blocco può durare al massimo un anno.';
  end if;
  if char_length(v_reason) > 100 then
    raise exception 'La nota può avere al massimo 100 caratteri.';
  end if;

  select string_agg(
           to_char(b.starts_at at time zone 'Europe/Rome', 'DD/MM "ore" HH24:MI')
             || ' ' || coalesce(c.first_name, w.first_name, b.first_name)
             || ' ' || coalesce(c.last_name, w.last_name, b.last_name),
           ', ' order by b.starts_at)
    into v_conflicts
  from public.bookings b
  left join public.customers c on c.id = b.customer_id
  left join public.walk_in_customers w on w.id = b.walk_in_customer_id
  where b.status = 'confirmed'
    and b.starts_at < p_ends_at
    and b.ends_at > p_starts_at;

  if v_conflicts is not null then
    raise exception 'In questo periodo ci sono appuntamenti: %. Disdicili dall''agenda (dopo aver avvisato i clienti) e poi riprova.', v_conflicts;
  end if;

  insert into public.blocked_periods (starts_at, ends_at, reason)
  values (p_starts_at, p_ends_at, v_reason)
  returning id into v_id;

  return v_id;
end;
$$;

create function public.delete_blocked_period(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  delete from public.blocked_periods where id = p_id;
  if not found then
    raise exception 'Blocco non trovato.';
  end if;
end;
$$;

-- ---------- Disdetta da parte di Nicolas ----------
-- Qualsiasi appuntamento confermato, senza il limite di un'ora.
create function public.staff_cancel_booking(p_booking_id uuid)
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
  set status = 'cancelled', cancelled_at = now()
  where id = p_booking_id and status = 'confirmed';

  if not found then
    raise exception 'Appuntamento non trovato o già disdetto.';
  end if;
end;
$$;

-- ---------- I clienti ----------
-- Tutti i clienti, con e senza account, in ordine di cognome. p_search cerca
-- in nome, cognome e telefono. kind = 'account' oppure 'walk_in'.
-- visits = appuntamenti passati (senza i saltati); no_shows e blocked per i
-- "non presentati".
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

-- Lo storico di un cliente: gli appuntamenti confermati, dal più recente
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

-- ---------- L'inserimento a mano ----------
-- Per un cliente dell'elenco (p_kind + p_customer_id) o per uno nuovo senza
-- account (p_customer_id null, più nome, cognome e telefono facoltativo).
-- Valgono: martedì–sabato, mezz'ore, 8:00–20:00, nessuna sovrapposizione.
-- NON valgono, perché decide Nicolas: preavviso di un'ora, limite dei 30
-- giorni, blocchi. Data entro un anno, avanti (al telefono) o indietro
-- (servizio già fatto).
create function public.staff_create_booking(
  p_kind text,
  p_customer_id uuid,
  p_first_name text,
  p_last_name text,
  p_phone text,
  p_service_ids text[],
  p_starts_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_first_name text := nullif(trim(p_first_name), '');
  v_last_name text := nullif(trim(p_last_name), '');
  v_phone text := nullif(trim(p_phone), '');
  v_customer_id uuid;      -- cliente con account
  v_walk_in_id uuid;       -- cliente senza account
  v_ids text[];
  v_found integer;
  v_total_minutes integer;
  v_slot_minutes integer;
  v_local timestamp;
  v_ends_at timestamptz;
  v_booking_id uuid;
begin
  if not public.is_staff() then
    raise exception 'Pagina riservata.';
  end if;

  -- Il cliente
  if p_customer_id is not null then
    if p_kind = 'account' and exists (select 1 from public.customers c where c.id = p_customer_id) then
      v_customer_id := p_customer_id;
    elsif p_kind = 'walk_in' and exists (select 1 from public.walk_in_customers w where w.id = p_customer_id) then
      v_walk_in_id := p_customer_id;
    else
      raise exception 'Cliente non trovato.';
    end if;
  else
    if v_first_name is null or v_last_name is null then
      raise exception 'Scrivi nome e cognome del cliente.';
    end if;
    if char_length(v_first_name) > 60 or char_length(v_last_name) > 60 then
      raise exception 'Nome e cognome possono avere al massimo 60 caratteri.';
    end if;
    -- Telefono facoltativo; se c'è, stesse regole della registrazione:
    -- da 9 a 15 cifre, "+" facoltativo all'inizio, spazi ammessi
    if v_phone is not null and (
         v_phone !~ '^\+?[0-9 ]+$'
         or char_length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 9 and 15) then
      raise exception 'Il telefono deve avere da 9 a 15 cifre.';
    end if;
  end if;

  -- I servizi: almeno uno, tutti esistenti e attivi
  select array_agg(distinct x) into v_ids from unnest(p_service_ids) as x;
  if v_ids is null then
    raise exception 'Scegli almeno un servizio.';
  end if;

  select count(*), sum(s.duration_minutes)
    into v_found, v_total_minutes
  from public.services s
  where s.id = any (v_ids) and s.is_active;

  if v_found <> cardinality(v_ids) then
    raise exception 'Uno dei servizi scelti non è disponibile.';
  end if;

  -- L'orario, in ora italiana
  if p_starts_at is null then
    raise exception 'Scegli giorno e ora.';
  end if;
  if p_starts_at < now() - interval '1 year' or p_starts_at > now() + interval '1 year' then
    raise exception 'La data deve essere entro un anno da oggi.';
  end if;

  v_slot_minutes := ceil(v_total_minutes / 30.0) * 30;
  v_local := p_starts_at at time zone 'Europe/Rome';
  v_ends_at := (v_local + make_interval(mins => v_slot_minutes)) at time zone 'Europe/Rome';

  if extract(isodow from v_local) not between 2 and 6 then
    raise exception 'Il salone è aperto da martedì a sabato.';
  end if;
  if extract(minute from v_local) not in (0, 30) or extract(second from v_local) <> 0 then
    raise exception 'Gli appuntamenti iniziano ogni mezz''ora.';
  end if;
  if v_local::time < time '08:00'
     or v_local + make_interval(mins => v_slot_minutes) > v_local::date + time '20:00' then
    raise exception 'L''appuntamento deve stare tra le 8:00 e le 20:00.';
  end if;

  -- Il cliente nuovo lo salviamo solo adesso, quando tutto il resto va bene
  if p_customer_id is null then
    insert into public.walk_in_customers (first_name, last_name, phone)
    values (v_first_name, v_last_name, v_phone)
    returning id into v_walk_in_id;
  end if;

  begin
    insert into public.bookings (starts_at, ends_at, customer_id, walk_in_customer_id, source)
    values (p_starts_at, v_ends_at, v_customer_id, v_walk_in_id, 'manual')
    returning id into v_booking_id;
  exception when exclusion_violation then
    raise exception 'In questo orario c''è già un altro appuntamento.';
  end;

  insert into public.booking_services (booking_id, service_id, price, duration_minutes)
  select v_booking_id, s.id, s.price, s.duration_minutes
  from public.services s
  where s.id = any (v_ids);

  return v_booking_id;
end;
$$;

-- ---------- Non presentati ----------
-- Segna "non presentato" (solo appuntamenti confermati già iniziati).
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

-- Toglie il segno (per un errore): sotto i 2 il cliente si sblocca da solo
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

-- Sblocca un cliente: il conteggio riparte da zero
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

-- Chi può chiamarle: solo chi ha fatto l'accesso (e poi, dentro, solo lo staff)
revoke execute on function public.get_agenda(timestamptz, timestamptz) from public, anon;
revoke execute on function public.get_blocked_periods() from public, anon;
revoke execute on function public.add_blocked_period(timestamptz, timestamptz, text) from public, anon;
revoke execute on function public.delete_blocked_period(bigint) from public, anon;
revoke execute on function public.staff_cancel_booking(uuid) from public, anon;
revoke execute on function public.get_customers(text) from public, anon;
revoke execute on function public.get_customer_history(text, uuid) from public, anon;
revoke execute on function public.staff_create_booking(text, uuid, text, text, text, text[], timestamptz) from public, anon;
revoke execute on function public.staff_mark_no_show(uuid) from public, anon;
revoke execute on function public.staff_unmark_no_show(uuid) from public, anon;
revoke execute on function public.staff_unblock_customer(text, uuid) from public, anon;

grant execute on function public.get_agenda(timestamptz, timestamptz) to authenticated;
grant execute on function public.get_blocked_periods() to authenticated;
grant execute on function public.add_blocked_period(timestamptz, timestamptz, text) to authenticated;
grant execute on function public.delete_blocked_period(bigint) to authenticated;
grant execute on function public.staff_cancel_booking(uuid) to authenticated;
grant execute on function public.get_customers(text) to authenticated;
grant execute on function public.get_customer_history(text, uuid) to authenticated;
grant execute on function public.staff_create_booking(text, uuid, text, text, text, text[], timestamptz) to authenticated;
grant execute on function public.staff_mark_no_show(uuid) to authenticated;
grant execute on function public.staff_unmark_no_show(uuid) to authenticated;
grant execute on function public.staff_unblock_customer(text, uuid) to authenticated;


-- ============================================================
-- 10. Email e promemoria
-- ============================================================
-- Il database chiama la Edge Function "booking-email"
-- (supabase/functions/booking-email/index.js), che spedisce con Resend.
-- Indirizzo e parola segreta NON stanno qui: stanno nel Vault di Supabase
-- (booking_email_url e booking_email_secret, vedi docs/database.md).
-- Regola d'oro: un'email che non parte non deve MAI bloccare una prenotazione.

-- ---------- I dati per l'email ----------
-- Nome, email, giorno, servizi e prezzi di una prenotazione. Contiene email e
-- telefono: la può usare SOLO la Edge Function (ruolo service_role).
-- Per una prenotazione senza account risponde null.
create function public.get_booking_email_data(p_booking_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', b.id,
    'status', b.status,
    'source', b.source,
    'starts_at', b.starts_at,
    'ends_at', b.ends_at,
    'first_name', c.first_name,
    'last_name', c.last_name,
    'phone', c.phone,
    'email', u.email,
    'services', coalesce((
      select jsonb_agg(
        jsonb_build_object('name', s.name, 'price', bs.price, 'from_price', s.from_price)
        order by sc.position, s.position
      )
      from public.booking_services bs
      join public.services s on s.id = bs.service_id
      join public.service_categories sc on sc.id = s.category_id
      where bs.booking_id = b.id
    ), '[]'::jsonb)
  )
  from public.bookings b
  join public.customers c on c.id = b.customer_id
  join auth.users u on u.id = b.customer_id
  where b.id = p_booking_id;
$$;

revoke execute on function public.get_booking_email_data(uuid) from public, anon, authenticated;
grant execute on function public.get_booking_email_data(uuid) to service_role;

-- ---------- Conferma, disdetta, spostamento ----------
-- La funzione del trigger: capisce cosa è successo (created / cancelled /
-- moved) e chiama la Edge Function. pg_net spedisce solo DOPO che la
-- prenotazione è stata salvata davvero. Ogni errore diventa solo un avviso
-- nei log (Logs → Postgres).
create function public.send_booking_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event text;
  v_old_starts_at timestamptz;
  v_url text;
  v_secret text;
begin
  -- Solo i clienti con account hanno un'email. Quelli inseriti a mano senza
  -- account (walk_in_customer_id) non ricevono nulla.
  if new.customer_id is null then
    return null;
  end if;

  -- Cosa è successo?
  if tg_op = 'INSERT' then
    if new.status <> 'confirmed' then
      return null;
    end if;
    v_event := 'created';
  elsif old.status = 'confirmed' and new.status = 'cancelled' then
    v_event := 'cancelled';
  elsif new.status = 'confirmed' and new.starts_at <> old.starts_at then
    v_event := 'moved';
    v_old_starts_at := old.starts_at;
  else
    return null;  -- nessun cambiamento che interessa al cliente
  end if;

  -- Indirizzo e parola segreta dal Vault
  select ds.decrypted_secret into v_url
  from vault.decrypted_secrets ds where ds.name = 'booking_email_url';
  select ds.decrypted_secret into v_secret
  from vault.decrypted_secrets ds where ds.name = 'booking_email_secret';

  if v_url is null or v_secret is null then
    raise warning 'Email prenotazione non inviata: mancano booking_email_url o booking_email_secret nel Vault.';
    return null;
  end if;

  perform net.http_post(
    url := v_url,
    body := jsonb_build_object(
      'booking_id', new.id,
      'event', v_event,
      'old_starts_at', v_old_starts_at,
      -- true se l'ha fatto Nicolas dall'agenda (disdetta o inserimento a mano)
      'by_staff', public.is_staff()
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_secret
    ),
    timeout_milliseconds := 10000
  );

  return null;
exception when others then
  -- Qualsiasi problema: avviso nei log (Logs → Postgres), prenotazione salva.
  raise warning 'Email prenotazione non inviata: %', sqlerrm;
  return null;
end;
$$;

revoke execute on function public.send_booking_email() from public, anon, authenticated;

create trigger bookings_send_email
after insert or update of status, starts_at on public.bookings
for each row execute function public.send_booking_email();

-- ---------- Promemoria: si riparte da capo ----------
-- A ogni prenotazione nuova o spostata rimette a posto le due colonne dei
-- promemoria. Se mancano meno di 24 ore (o 2 ore) il promemoria si segna
-- subito come sbrigato: il cliente ha appena ricevuto la conferma.
create function public.reset_booking_reminders()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' or new.starts_at <> old.starts_at then
    -- Vuoto = da mandare; now() = saltato, perché manca troppo poco
    new.reminder_24h_done_at :=
      case when new.starts_at < now() + interval '24 hours' then now() end;
    new.reminder_2h_done_at :=
      case when new.starts_at < now() + interval '2 hours' then now() end;
  end if;
  return new;
end;
$$;

revoke execute on function public.reset_booking_reminders() from public, anon, authenticated;

-- BEFORE: cambia la riga prima che venga salvata
create trigger bookings_reset_reminders
before insert or update of starts_at on public.bookings
for each row execute function public.reset_booking_reminders();

-- ---------- Promemoria: il controllo ----------
-- Trova gli appuntamenti tra 24 ore o tra 2 ore senza promemoria e chiama la
-- Edge Function per ognuno. Restituisce quanti ne ha fatti partire (per
-- provarla a mano: select public.send_due_reminders();).
create function public.send_due_reminders()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
  v_booking record;
  v_count integer := 0;
begin
  select ds.decrypted_secret into v_url
  from vault.decrypted_secrets ds where ds.name = 'booking_email_url';
  select ds.decrypted_secret into v_secret
  from vault.decrypted_secrets ds where ds.name = 'booking_email_secret';

  if v_url is null or v_secret is null then
    raise warning 'Promemoria non inviati: mancano booking_email_url o booking_email_secret nel Vault.';
    return 0;
  end if;

  -- Prima quelli di 2 ore: se per qualche motivo il promemoria del giorno
  -- prima non è partito (es. database in pausa), lo segniamo come sbrigato,
  -- così il cliente non riceve due promemoria uno dopo l'altro.
  -- L'update segna il promemoria e restituisce le righe: ognuna parte una
  -- volta sola, anche se il controllo girasse due volte insieme.
  for v_booking in
    update public.bookings b
    set reminder_2h_done_at = now(),
        reminder_24h_done_at = coalesce(b.reminder_24h_done_at, now())
    where b.status = 'confirmed'
      and b.customer_id is not null
      and b.reminder_2h_done_at is null
      and b.starts_at > now()
      and b.starts_at <= now() + interval '2 hours'
    returning b.id
  loop
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('booking_id', v_booking.id, 'event', 'reminder_2h', 'by_staff', false),
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_secret),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;

  -- Poi quelli del giorno prima
  for v_booking in
    update public.bookings b
    set reminder_24h_done_at = now()
    where b.status = 'confirmed'
      and b.customer_id is not null
      and b.reminder_24h_done_at is null
      and b.starts_at > now()
      and b.starts_at <= now() + interval '24 hours'
    returning b.id
  loop
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('booking_id', v_booking.id, 'event', 'reminder_24h', 'by_staff', false),
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_secret),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

revoke execute on function public.send_due_reminders() from public, anon, authenticated;

-- L'orologio: ogni 15 minuti (al minuto 0, 15, 30 e 45 di ogni ora).
-- Si vede in Integrations → Cron del pannello Supabase.
-- Per fermarlo: select cron.unschedule('promemoria-email');
select cron.schedule('promemoria-email', '*/15 * * * *', 'select public.send_due_reminders()');

commit;
