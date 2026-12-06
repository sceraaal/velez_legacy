# Database – Velez Legacy Barber

Il database è un progetto **Supabase** (PostgreSQL) nella regione **Central EU
(Frankfurt)**, `eu-central-1`, piano Free. L'account è di Simona.

## Tabelle

### `service_categories` – le sezioni del listino

| Colonna | Tipo | Note |
| --- | --- | --- |
| `id` | testo, chiave primaria | nome breve, es. `taglio` |
| `name` | testo | titolo mostrato, es. "Taglio" |
| `position` | numero | ordine nel listino (1 = prima) |

### `services` – i servizi

| Colonna | Tipo | Note |
| --- | --- | --- |
| `id` | testo, chiave primaria | es. `taglio-barber` |
| `category_id` | testo, chiave esterna → `service_categories.id` | la sezione |
| `name` | testo | nome mostrato |
| `description` | testo, facoltativo | cosa comprende il trattamento, mostrata nel listino (migrazione 9) |
| `price` | numero con 2 decimali, mai negativo | prezzo in euro |
| `from_price` | sì/no | `true` = mostra "da €X" (servizi tecnici) |
| `duration_minutes` | numero intero, maggiore di zero | durata, servirà al calendario |
| `position` | numero | ordine dentro la sezione |
| `is_active` | sì/no | `false` = nascosto dal sito, ma non cancellato |

### `bookings` – le prenotazioni (passo 4, cliente dalla Fase 1 passo 2)

| Colonna | Tipo | Note |
| --- | --- | --- |
| `id` | codice unico (uuid) | generato dal database |
| `starts_at` / `ends_at` | data e ora | fine arrotondata alla mezz'ora successiva |
| `customer_id` | uuid → `customers.id`, facoltativo | il cliente con l'account che ha prenotato |
| `first_name`, `last_name` | testo, facoltativi | solo prenotazioni della prova e, dal passo 5, quelle inserite a mano |
| `phone`, `email` | testo, facoltativi | come sopra |
| `privacy_accepted_at` | data e ora, facoltativo | come sopra |
| `status` | `confirmed` o `cancelled` | una disdetta libera l'orario |
| `cancelled_at` | data e ora, facoltativo | quando è stata disdetta (migrazione 7) |
| `no_show_at` | data e ora, facoltativo | quando Nicolas l'ha segnata "non presentato" (migrazione 16) |
| `created_at` | data e ora | |

Vincolo `bookings_no_overlap`: due prenotazioni confermate non possono
sovrapporsi nel tempo, nemmeno se arrivano nello stesso istante.
Vincolo `bookings_has_customer`: ogni prenotazione ha `customer_id` oppure nome
e cognome. Per i clienti con l'account i dati si leggono da `customers`.

### `booking_services` – i servizi di ogni prenotazione

`booking_id`, `service_id`, e `price` / `duration_minutes` **copiati al momento
della prenotazione** (se un prezzo cambia, le prenotazioni vecchie restano giuste).

### `blocked_periods` – ferie e impegni di Nicolas

`starts_at`, `ends_at`, `reason` (nota interna). In quei periodi non si prenota.

### `customers` – i profili dei clienti (Fase 1, passo 1)

| Colonna | Tipo | Note |
| --- | --- | --- |
| `id` | uuid, chiave primaria → `auth.users.id` | lo stesso codice dell'account |
| `first_name`, `last_name` | testo | |
| `phone` | testo | stessi controlli di `create_booking` |
| `privacy_accepted_at` | data e ora | prova del consenso all'informativa |
| `no_shows_reset_at` | data e ora, facoltativo | ultimo sblocco da parte di Nicolas (migrazione 16) |
| `created_at` | data e ora | |

Email e password stanno solo negli account di Supabase Auth (`auth.users`, la
password cifrata). Il profilo lo crea il trigger `on_auth_user_created` con la
funzione `create_customer_profile`, leggendo nome, cognome, telefono e consenso
che il sito manda alla registrazione. Il trigger `customers_capitalize_name`
(migrazione 8) mette la maiuscola all'iniziale di ogni parola di nome e cognome
se manca ("simona d'angelo" → "Simona D'Angelo"), senza toccare il resto. Un account creato a mano dal pannello
(senza questi dati) non ha profilo: è il caso dell'account di Nicolas.

### `walk_in_customers` – i clienti senza account (Fase 1, passo 5b)

| Colonna | Tipo | Note |
| --- | --- | --- |
| `id` | uuid, chiave primaria | |
| `first_name`, `last_name` | testo | iniziale maiuscola automatica (trigger) |
| `phone` | testo, facoltativo | |
| `no_shows_reset_at` | data e ora, facoltativo | ultimo sblocco (migrazione 16) |
| `created_at` | data e ora | |

Li inserisce Nicolas dall'agenda ("+ Nuovo appuntamento" → Nuovo). RLS attiva
e nessun permesso per il sito: si passa solo da `staff_create_booking`.
In `bookings` le colonne `walk_in_customer_id` (il cliente senza account) e
`source` (`online` = dal sito, `manual` = inserita da Nicolas). Ogni
prenotazione ha al massimo un cliente (`bookings_one_customer`).

### `staff` – gli account del barbiere (Fase 1, passo 4)

| Colonna | Tipo | Note |
| --- | --- | --- |
| `user_id` | uuid, chiave primaria → `auth.users.id` | l'account di Nicolas |
| `created_at` | data e ora | |

Chi è in questa tabella vede l'agenda (`/agenda`). Si riempie **solo** dall'SQL
Editor (vedi "Come si fa a… dare l'agenda a Nicolas"): RLS attiva e nessun
permesso per `anon` e `authenticated`, quindi dal sito nessuno la legge o ci si
aggiunge.

## Funzioni

- `get_busy_periods(da, a)` – restituisce solo inizio e fine dei periodi occupati
  (prenotazioni confermate e blocchi), massimo 40 giorni per richiesta. Nessun dato
  personale.
- `create_booking(servizi, inizio)` (migrazione 6) – prende il cliente dal login
  (`auth.uid()`): serve l'accesso e un profilo in `customers`. Controlla le regole
  di `docs/regole-progetto.md` (martedì–sabato, inizio ogni 30 minuti, 8:00–20:00
  servizio compreso, almeno 1 ora e al massimo 30 giorni prima, niente
  sovrapposizioni o blocchi), calcola durata e prezzo dal database e salva.
  Restituisce anche il nome del cliente per la schermata di conferma. Gli errori
  sono messaggi in italiano con il Lei, pronti da mostrare. La può chiamare solo
  il ruolo `authenticated`. (La versione della migrazione 3, con nome, telefono
  ed email, è stata tolta.)

- `check_booking_slot(inizio, minuti)` (migrazione 7) – **le regole sugli orari in
  un posto solo**: giorni, mezz'ore, 8:00–20:00, preavviso di 1 ora, 30 giorni,
  ferie. La usano `create_booking` e `reschedule_booking`; dal sito non si può
  chiamare. Se Nicolas cambia gli orari, si cambia qui (con una nuova migrazione)
  e in `src/lib/availability.js`.
- `get_my_bookings()` – le prenotazioni confermate di chi ha fatto l'accesso, con
  nomi dei servizi, prezzo e durata. Solo le sue.
- `cancel_booking(id)` – disdice una sua prenotazione confermata, se manca più di
  un'ora; segna `cancelled_at`.
- `reschedule_booking(id, nuovo inizio)` – sposta una sua prenotazione (stessi
  servizi), se manca più di un'ora. Aggiorna la stessa riga: se il nuovo orario
  non va bene, il vecchio resta.

- `is_staff()` (migrazione 11) – "chi ha fatto l'accesso è nella tabella
  `staff`?". La usano le altre funzioni; dal sito non si può chiamare.
- `am_i_staff()` – la stessa domanda per il sito: risponde solo true o false.
  Dopo l'accesso, se l'account non ha profilo cliente ed è staff, il sito porta
  Nicolas all'agenda.
- `get_agenda(da, a)` – gli appuntamenti confermati che iniziano nel periodo
  (massimo 40 giorni), con nome, cognome, telefono, email, servizi, prezzo e
  durata. Solo per lo staff: a tutti gli altri risponde "Pagina riservata.".
  Per le prenotazioni vecchie della prova (senza cliente collegato) prende i
  dati scritti nella prenotazione.

- `get_blocked_periods()` (migrazione 12) – i blocchi non ancora finiti.
- `add_blocked_period(inizio, fine, nota)` – salva un blocco; se nel periodo ci
  sono appuntamenti confermati non salva nulla e risponde con l'elenco ("17/11
  ore 09:00 Mario Rossi, ..."), così Nicolas li disdice prima.
- `delete_blocked_period(id)` – toglie un blocco.
- `staff_cancel_booking(id)` – Nicolas disdice un appuntamento confermato,
  senza il limite di un'ora; segna `cancelled_at`.

- `get_customers(ricerca)` (migrazione 13) – i clienti con e senza account, in
  ordine di cognome, con visite passate, ultima visita e prossimo appuntamento.
  La ricerca guarda nome, cognome e telefono.
- `get_customer_history(tipo, id)` – gli appuntamenti confermati di un cliente,
  dal più recente, con `source`.
- `staff_create_booking(tipo, id, nome, cognome, telefono, servizi, inizio)` –
  inserimento a mano, per un cliente dell'elenco o per uno nuovo senza account.
  Valgono martedì–sabato, mezz'ore, 8:00–20:00 e niente sovrapposizioni; NON
  valgono preavviso di un'ora, limite di 30 giorni e blocchi (decide Nicolas).
  Data entro un anno, avanti o indietro.
- La migrazione 13 aggiorna anche `get_agenda` e `add_blocked_period` perché
  mostrino il nome dei clienti senza account.

- `count_no_shows(id)` e `is_customer_blocked(id)` (migrazione 16, interne) –
  quanti appuntamenti saltati contano per un cliente (quelli segnati dopo
  l'ultimo sblocco) e se è bloccato (**2 o più**). Il blocco non è salvato da
  nessuna parte: si ricalcola sempre dal conteggio. Per cambiare la regola
  (es. dal terzo) si cambia il 2 in `is_customer_blocked`.
- `staff_mark_no_show(id)` – segna "non presentato" un appuntamento confermato
  già iniziato; risponde true se ora il cliente è bloccato.
- `staff_unmark_no_show(id)` – toglie il segno (errore): se il cliente scende
  sotto 2, si sblocca da solo.
- `staff_unblock_customer(tipo, id)` – sblocca: il conteggio riparte da zero.
- `am_i_blocked()` – per il sito: "chi ha fatto l'accesso è bloccato?".
- La migrazione 16 aggiorna anche `create_booking` (rifiuta i bloccati),
  `get_agenda` (`no_show`, `customer_blocked`), `get_customers` (`no_shows`,
  `blocked`; le visite non contano i saltati) e `get_customer_history`
  (`no_show`). Spostare e disdire gli appuntamenti già presi resta possibile.
  Segnare un "non presentato" non manda email.

Le funzioni dell'agenda (migrazioni 11, 12, 13 e 16) controllano per prima cosa
`is_staff()`: a chi non è staff rispondono "Pagina riservata.".

Sono tutte `security definer`: lavorano con i permessi di chi le ha create, così
il cliente prenota, legge, disdice e sposta solo le sue prenotazioni senza poter
leggere la tabella `bookings`. Le ultime tre e `create_booking` le può chiamare
solo il ruolo `authenticated`.

## Sicurezza (RLS)

`customers`: chi ha fatto il login legge **solo la propria riga**; nessuno
(nemmeno il cliente) può aggiungere o modificare righe dal sito. I visitatori
non vedono nulla.

RLS è attiva su entrambe le tabelle. Il sito usa la chiave **pubblica**
(`sb_publishable_...`), cioè il ruolo `anon`, che può solo:

- leggere tutte le categorie;
- leggere i servizi con `is_active = true`.

Chi ha fatto l'accesso usa il ruolo `authenticated`, che per il listino ha le
stesse regole (migrazione 5). **Da ricordare:** ogni regola RLS pensata "per
tutti" va scritta `to anon, authenticated`, altrimenti i clienti dentro il loro
account non vedono nulla.

Le tabelle `bookings`, `booking_services` e `blocked_periods` hanno RLS attiva e
**nessun permesso** per `anon` e `authenticated`: dal sito si possono solo chiamare
le due funzioni.

Sul listino non c'è nessuna regola per aggiungere, modificare o cancellare, e in più i ruoli
`anon` e `authenticated` hanno solo il permesso SELECT (migrazione 2): dal sito non
si può cambiare nulla. Due protezioni: senza la migrazione 2 un tentativo di
modifica "riesce" ma cambia zero righe; con la migrazione 2 viene rifiutato con
`permission denied`. La chiave **segreta** non si usa e non va mai nel codice.

## Come si fa a…

- **Cambiare un prezzo o un nome**: pannello Supabase → Table Editor → `services`
  → doppio clic sulla cella → modifica → invio. La pagina lo mostra al prossimo
  caricamento.
- **Nascondere un servizio**: metti `is_active` a `false`. Per farlo ricomparire,
  rimettilo a `true`.
- **Vedere le prenotazioni**: Table Editor → `bookings` (i servizi di ognuna in
  `booking_services`).
- **Bloccare ferie o un impegno**: dalla pagina `/agenda` → linguetta Blocchi
  (passo 5a). In alternativa, dall'SQL Editor, scrivendo l'ora italiana in
  chiaro (il Table Editor mostra gli orari in UTC, un'ora indietro d'inverno e due
  d'estate, ed è facile sbagliare):
  ```sql
  insert into public.blocked_periods (starts_at, ends_at, reason)
  values ('2026-11-04 08:00 Europe/Rome', '2026-11-04 20:00 Europe/Rome', 'ferie');
  ```
  Per più giorni di fila basta mettere il primo giorno alle 8:00 e l'ultimo alle
  20:00. Per togliere un blocco: Table Editor → `blocked_periods` → cancella la riga.
- **Vedere i clienti registrati**: Table Editor → `customers`; le email sono in
  Authentication → Users.
- **Creare un cliente di prova senza email**: Authentication → Users → Add user →
  Create new user, con "Auto Confirm User" acceso. Poi, nell'SQL Editor:
  ```sql
  insert into public.customers (id, first_name, last_name, phone, privacy_accepted_at)
  select id, 'Prova', 'Due', '3330000000', now() from auth.users
  where email = 'email-del-cliente-di-prova@esempio.it';
  ```
- **Dare l'agenda a Nicolas** (una volta sola): crea il suo account da
  Authentication → Users → Add user → Create new user, con "Auto Confirm User"
  acceso e una password di almeno 8 caratteri. **Non** inserirlo in
  `customers`. Poi, nell'SQL Editor:
  ```sql
  insert into public.staff (user_id)
  select id from auth.users where email = 'email-di-nicolas@esempio.it';
  ```
  Deve rispondere `INSERT 0 1` (se dice `INSERT 0 0` l'email è scritta
  diversamente). Nicolas accede da "Accedi" e il sito lo porta su `/agenda`.
  Per togliere l'accesso: Table Editor → `staff` → cancella la riga.
- **Aggiungere un servizio**: Table Editor → `services` → Insert row. Servono
  `id` (nuovo, in minuscolo con i trattini), `category_id`, `name`, `price`,
  `duration_minutes`, `position` e, se serve, `description`.
- **Cambiare una descrizione**: Table Editor → `services` → cella `description`.
  Per toglierla, svuota la cella (diventa NULL).

## File SQL nel repository

- `supabase/migrations/` – le modifiche alla struttura del database, una per file,
  in ordine di data. Ogni file si lancia **una volta sola** nell'SQL Editor.
  - `20261103120000_listino.sql` – tabelle del listino e regole RLS.
  - `20261103130000_listino_solo_lettura.sql` – toglie ai ruoli `anon` e
    `authenticated` i permessi di modifica che Supabase può dare in automatico.
  - `20261103140000_prenotazioni.sql` – prenotazioni, blocchi e le due funzioni.
  - `20261107120000_clienti.sql` – profili dei clienti e trigger di registrazione.
  - `20261107130000_listino_per_clienti.sql` – le regole del listino valgono anche
    per chi ha fatto l'accesso (prima vedeva un listino vuoto).
  - `20261108120000_prenotazioni_clienti.sql` – si prenota solo con l'account:
    `customer_id` e nuova `create_booking`.
  - `20261108130000_miei_appuntamenti.sql` – regole sugli orari in comune,
    `get_my_bookings`, `cancel_booking`, `reschedule_booking`, `cancelled_at`.
  - `20261108140000_nomi_maiuscola.sql` – iniziale maiuscola automatica per nome
    e cognome dei clienti, anche quelli già salvati.
  - `20261109120000_listino_nuovo.sql` – colonna `description`, sezione
    Skincare e i 6 servizi nuovi del listino del 2026-11-09.
  - `20261109130000_servizi_tecnici_nuovi.sql` – Colpi di sole e Decolorazione
    totale nei servizi tecnici.
  - `20261109140000_area_nicolas.sql` – tabella `staff`, `is_staff`,
    `am_i_staff` e `get_agenda` per l'agenda di Nicolas.
  - `20261110120000_blocchi_e_disdetta_nicolas.sql` – blocchi e disdetta
    dall'agenda di Nicolas.
  - `20261110130000_clienti_e_inserimento_a_mano.sql` – clienti senza account,
    elenco clienti, storico e inserimento a mano.
  - `20261117120000_email_prenotazioni.sql` – pg_net, `get_booking_email_data`
    e il trigger `bookings_send_email` per le email delle prenotazioni.
  - `20261117130000_promemoria_email.sql` – colonne `reminder_24h_done_at` e
    `reminder_2h_done_at`, trigger `bookings_reset_reminders`,
    `send_due_reminders` e il lavoro pg_cron `promemoria-email`.
  - `20261206120000_clienti_non_presentati.sql` – `no_show_at`,
    `no_shows_reset_at`, blocco automatico dal secondo appuntamento saltato,
    sblocco, `am_i_blocked`.
- `supabase/functions/booking-email/index.js` – la Edge Function che scrive e
  spedisce le email (vedi "Email delle prenotazioni").
- `supabase/config.toml` – impostazioni della CLI per la Edge Function.
- `supabase/pulizia-prima-del-lancio.sql` – NON è una migrazione: cancella
  prenotazioni, clienti a mano e account di prova (tranne Nicolas). Si lancia a
  mano una volta sola, il giorno del lancio.
- `supabase/seed.sql` – i dati iniziali del listino (2026-11-03). Serve solo per
  un database nuovo: i prezzi aggiornati stanno nel database, non qui.
  Su un database nuovo l'ordine è: migrazioni 1-8, poi `seed.sql`, poi le
  migrazioni dalla 9 in poi (la 9 e la 10 aggiungono i servizi nuovi ai 14 del seed).

Quando cambiamo la struttura (per esempio le prenotazioni al passo 4) aggiungiamo
un nuovo file in `supabase/migrations/`, non modifichiamo quelli già lanciati.

## Email delle prenotazioni (Fase 1, passi 6b e 6c)

Quando una prenotazione di un cliente **con account** nasce, viene disdetta o
spostata, il cliente riceve un'email. Chi non ha account (inserito a mano) no.
Se l'ha fatto il cliente (non Nicolas dall'agenda), anche Nicolas riceve un
avviso breve su nicovelez97@gmail.com (passo 6c): rispondendo, scrive al cliente.

Il percorso:
1. Il trigger `bookings_send_email` (migrazione 14) nota la modifica e, con
   l'estensione **pg_net**, chiama la Edge Function `booking-email`. Le passa
   l'id della prenotazione, cosa è successo (`created`, `cancelled`, `moved`),
   il vecchio orario se spostata e se l'ha fatto Nicolas (`by_staff`).
2. La Edge Function (`supabase/functions/booking-email/index.js`) controlla la
   parola segreta, legge i dati con `get_booking_email_data` (solo per il ruolo
   `service_role`) e spedisce l'email con Resend.
3. Se qualcosa va storto la prenotazione resta salva: l'errore finisce nei log.

Segreti (mai nel repository):

| Dove | Nome | Cosa |
| --- | --- | --- |
| Vault del database (SQL) | `booking_email_url` | `https://<codice-progetto>.supabase.co/functions/v1/booking-email` |
| Vault del database (SQL) | `booking_email_secret` | parola segreta lunga, generata dal database |
| Edge Functions → Secrets | `BOOKING_EMAIL_SECRET` | la stessa parola segreta del Vault |
| Edge Functions → Secrets | `RESEND_API_KEY` | chiave Resend "booking-email" (solo invio) |

Mettere online la Edge Function (dal terminale di VS Code, nella cartella del
progetto): `npx supabase login` la prima volta, poi
`npx supabase functions deploy booking-email --project-ref <codice-progetto> --use-api`.
`supabase/config.toml` dice alla CLI che il file è `index.js` e che il
controllo del login (Verify JWT) va spento. Ogni volta che si cambia
`index.js` va rilanciato il comando.

Se un'email non arriva:
- Resend → **Emails**: se l'invio c'è, il problema è nella consegna.
- Supabase → Edge Functions → `booking-email` → **Logs**: errori della funzione
  (es. chiave Resend sbagliata, parola segreta diversa → 401).
- SQL Editor: `select * from net._http_response order by created desc limit 5;`
  mostra le ultime risposte della funzione al database (status 200 = tutto ok).
- Logs → Postgres: l'avviso "Email prenotazione non inviata" se mancano i
  segreti nel Vault.

## Promemoria via email (migrazione 15)

Il lavoro **pg_cron** `promemoria-email` (l'orologio del database) lancia ogni
15 minuti `send_due_reminders()`, che cerca gli appuntamenti confermati di
clienti con account che iniziano entro 24 ore (o entro 2 ore) e non hanno
ancora avuto il promemoria, li segna e chiama la Edge Function `booking-email`
con `event` = `reminder_24h` o `reminder_2h`.

- `reminder_24h_done_at` / `reminder_2h_done_at`: quando il promemoria è stato
  inviato o saltato. Il trigger `bookings_reset_reminders` le rimette vuote a
  ogni prenotazione nuova o spostata, e le segna subito se mancano meno di 24
  ore (o 2 ore): il cliente ha appena ricevuto la conferma.
- Se il database è stato in pausa e i due promemoria sono "in ritardo" insieme,
  parte solo quello delle 2 ore.
- Vedere il lavoro e le sue esecuzioni: pannello Supabase → **Integrations →
  Cron**. Provare subito a mano: `select public.send_due_reminders();` (risponde
  quanti promemoria ha fatto partire).
- Fermare i promemoria: `select cron.unschedule('promemoria-email');`

## Impostazioni del login (pannello Supabase)

- Authentication → Sign In / Providers → **Email**: attivo, "Confirm email"
  acceso, lunghezza minima della password **8** (lo stesso numero sta in
  `src/lib/customer.js`).
- Authentication → URL Configuration: **Site URL** `https://velezlegacybarber.it`
  (dal 2026-11-17); in **Redirect URLs** va aggiunto ogni indirizzo dove gira il
  sito (`https://velezlegacybarber.it`, `https://www.velezlegacybarber.it`, in
  locale `http://localhost:5173`, il link di prova
  `https://velez-legacy.pages.dev`). È dove i link delle email riportano il
  cliente.
- Le email del login partono da **Resend** (passo 6a), non dal servizio di prova
  di Supabase (che arriva solo agli indirizzi del team). Authentication → Emails →
  **SMTP Settings** → "Enable custom SMTP":
  - Sender email `prenotazioni@velezlegacybarber.it`, Sender name
    `Velez Legacy Barber`
  - Host `smtp.resend.com`, Port `465`, Username `resend`, Password = la chiave
    API di Resend "supabase-smtp" (solo invio). La chiave non va mai nel
    repository: se si perde, se ne crea una nuova su Resend e si incolla qui.
- Authentication → Emails → **Templates**: "Confirm signup" e "Reset password"
  usano i testi di `supabase/templates/` (oggetto scritto in cima a ogni file).
  Se si cambia un testo, si cambia il file e poi si incolla di nuovo.
  Il logo delle email è `public/email/logo.png`, servito dal sito: il nome del
  file non va cambiato.

## Collegamento dal sito

- `src/lib/supabase.js` crea il client con `VITE_SUPABASE_URL` e
  `VITE_SUPABASE_PUBLISHABLE_KEY`, presi da `.env.local` (vedi `.env.example`).
- `src/lib/priceList.js` legge il listino.
- `src/lib/auth.js` registrazione, accesso, uscita, password dimenticata e
  lettura del profilo; `src/lib/useAuth.js` dice alla pagina chi ha fatto il login.
- Online (Cloudflare Pages) le stesse due variabili andranno nelle impostazioni
  del progetto.

## Da tenere d'occhio

- **Pausa del piano Free**: dopo 7 giorni senza attività il progetto va in pausa e
  il listino smette di caricarsi finché non lo si riattiva dal pannello (Resume
  project; i dati restano). Per i primi mesi restiamo sul Free: la "sveglia"
  `.github/workflows/sveglia-supabase.yml` legge il listino ogni mattina, così
  il progetto non resta mai fermo. Se il lavoro diventa rosso, GitHub manda
  un'email: controllare che il progetto non sia in pausa e che i segreti
  `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` del repository siano giusti.
