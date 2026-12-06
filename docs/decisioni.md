# Registro delle decisioni – Velez Legacy Barber

Una voce per ogni scelta importante: cosa abbiamo deciso e **perché**.
Serve a ricordarsi il motivo tra qualche mese, prima di cambiare idea.
Le voci più recenti stanno in alto.

---

## 2026-12-06 – Prove automatiche su una copia locale (Playwright)

**Decisione** (scelta di Simona): oltre alle prove a mano, un insieme di prove
automatiche con Playwright in `tests/e2e/`, che girano su una copia di
Supabase sul computer (Docker), con i "travestimenti" iPhone, Android e
computer. Istruzioni in `tests/e2e/LEGGIMI.md`.

**Perché**
- Si possono rifare in 3 minuti dopo ogni modifica, invece di chiedere ogni
  volta a Nicolas di riprovare tutto.
- Nessun rischio: niente dati veri, nessuna email vera (casella finta Mailpit
  e un finto Resend), costo zero.
- La Edge Function legge l'indirizzo di Resend da `RESEND_API_URL` solo se
  impostato (nelle prove); online non c'è e si usa Resend come prima.

**Limiti:** l'"iPhone" è Chrome con le misure dell'iPhone, non Safari; le
email si controllano nel testo, non nella grafica di Gmail; il giudizio di
Nicolas sull'uso resta insostituibile. Una prova breve su telefoni veri resta.

---

## 2026-12-06 – Un file base per il database, stesso progetto Supabase

**Decisione** (scelta di Simona): le 16 migrazioni diventano un solo file
base, `supabase/migrations/20261206130000_base.sql`, ordinato per argomento.
Le vecchie restano in `supabase/archivio-migrazioni/`. Il progetto Supabase
online resta lo stesso e non viene toccato.

**Perché**
- Le migrazioni le abbiamo sempre lanciate a mano dall'SQL Editor, quindi
  Supabase non tiene un registro: riordinare i file non cambia nulla nel
  database online, nessun rischio per dati e impostazioni.
- Un file solo da leggere per capire tutto il database, invece di 16 file in
  cui una funzione può essere riscritta tre volte.
- Il file è stato confrontato con il database online (tabelle, colonne,
  vincoli, indici, regole RLS, trigger, funzioni e permessi): sono uguali.
  Unica differenza voluta: sul listino `anon` e `authenticated` hanno solo la
  lettura, senza il permesso tecnico MAINTAIN che Supabase dava in automatico
  (non serve al sito).

**Alternative scartate**
- Progetto Supabase nuovo: andavano rifatti SMTP di Resend, segreti del Vault,
  Edge Function, promemoria, account di Nicolas e chiavi su Cloudflare e
  GitHub, con più lavoro e più rischi, senza un vero vantaggio.
- Lasciare le 16 migrazioni: funziona, ma è più difficile da leggere e
  mantenere.

---

## 2026-12-06 – Clienti non presentati: blocco calcolato, non salvato

**Decisione** (scelte di Simona, anticipate dalla Fase 2)
- Il blocco scatta dal **secondo** appuntamento saltato, anche per i clienti
  senza account; Nicolas può comunque fissare loro appuntamenti a mano.
- Gli appuntamenti futuri di chi viene bloccato restano validi.
- Un "non presentato" si può annullare; lo sblocco fa ripartire il conteggio
  da zero.
- Nessuna email al cliente: il messaggio compare solo quando prova a prenotare.
- Si può segnare da quando l'appuntamento è iniziato, senza limite indietro.

**Perché** il blocco non è una colonna "bloccato sì/no": il database conta gli
appuntamenti saltati dopo l'ultimo sblocco (`no_shows_reset_at`). Così
annullare un segno messo per errore sblocca da solo, e conteggio e blocco non
possono mai essere in disaccordo.

---

## 2026-11-17 – Lancio: Supabase Free con "sveglia", stesso progetto (Fase 1, passo 7)

**Decisione**
- Per i primi mesi Supabase resta sul piano **Free** (scelta di Nicolas).
- Contro la pausa dopo 7 giorni senza attività: un lavoro automatico gratuito di
  GitHub Actions (`.github/workflows/sveglia-supabase.yml`) legge il listino una
  volta al giorno.
- Si resta sul **progetto Supabase attuale**: si cancellano solo i dati di prova
  con `supabase/pulizia-prima-del-lancio.sql`.

**Perché**
- La documentazione di Supabase conta come attività le richieste del sito e le
  visite al pannello; non dice nulla di pg_cron (il promemoria interno), quindi
  non ci affidiamo a quello.
- Sul progetto attuale sono già configurati SMTP di Resend, segreti, Edge
  Function, promemoria e account di Nicolas: un progetto nuovo vorrebbe dire
  rifare tutto, con più rischio di errori e nessun vantaggio vero.

**Limiti da ricordare**
- Nei repository pubblici GitHub spegne i lavori a orario dopo 60 giorni senza
  commit (avvisa per email): si riaccende da Actions con "Enable workflow".

---

## 2026-11-17 – Solo email, niente SMS né notifiche push (Fase 1, passo 6)

**Decisione** (proposta di Simona, accettata da Nicolas)
- Clienti e Nicolas ricevono solo email, spedite con **Resend** dal dominio
  velezlegacybarber.it. Anche i promemoria (1 giorno e 2 ore prima) sono email.
- Mittente "Velez Legacy Barber" <prenotazioni@velezlegacybarber.it>; le
  risposte dei clienti arrivano a nicovelez97@gmail.com. Resend tiene i dati in
  Europa (Irlanda).
- Le email del login (conferma account, password dimenticata) passano da Resend
  tramite lo SMTP personalizzato di Supabase; i testi sono in
  `supabase/templates/`.
- Le email delle prenotazioni partono da un trigger nel database che chiama una
  Edge Function (passo 6b), messa online con `npx supabase functions deploy`.
- Un appuntamento inserito a mano da Nicolas per un cliente con account manda
  la conferma al cliente.

**Perché**
- Costo 0 €: Resend gratis fino a 3.000 email al mese e 100 al giorno; gli SMS
  costerebbero circa 20-30 € al mese.
- Un servizio in meno da pagare e gestire. Le notifiche push su iPhone
  funzionano solo se l'app è salvata sulla schermata home.
- Partendo dal database, l'email parte anche se il cliente chiude la pagina, e
  la chiave segreta di Resend non passa mai dal sito.

**Da ricordare**
- Se tanti clienti saltano gli appuntamenti, gli SMS si possono aggiungere più
  avanti.
- Nell'informativa privacy (passo 7) Resend va nominato tra i fornitori che
  ricevono i dati dei clienti.

---

## 2026-11-10 – Clienti senza account e inserimento a mano (Fase 1, passo 5b)

**Decisione**
- I clienti senza account stanno in una tabella a parte, `walk_in_customers`
  (nome, cognome, telefono facoltativo), non dentro la prenotazione.
- L'inserimento a mano vale anche nel futuro (prenotazioni al telefono) e non
  rispetta il preavviso né i 30 giorni: decide Nicolas.
- Il modulo mostra solo giorni e orari liberi, come per i clienti (scelta di
  Simona): meglio non vedere un orario occupato che sceglierlo e scoprirlo dopo.
  Per prenotare dentro un blocco, Nicolas prima toglie il blocco.
- Elenco clienti con ricerca; la scheda mostra contatti e appuntamenti.

**Perché**
- Con una tabella a parte la volta dopo Nicolas ritrova il cliente nell'elenco
  e lo storico resta unito.
- Nicolas conosce la sua agenda: le regole pensate per i clienti online
  (preavviso, 30 giorni) lo bloccherebbero senza motivo.

**Da ricordare**
- Chi viene registrato a mano lascia i suoi dati in salone: l'informativa
  privacy (passo 7) deve valere anche per lui.

---

## 2026-11-10 – Blocchi e disdetta dall'agenda (Fase 1, passo 5a)

**Decisione**
- Il passo 5 è diviso in due: 5a (blocchi e disdetta), 5b (clienti, storico e
  inserimento a mano).
- Un blocco sopra appuntamenti già presi **non si salva**: il database elenca
  chi è prenotato.
- Nicolas può solo disdire, non spostare: per spostare disdice e reinserisce a
  mano (5b).

**Perché**
- Due PR più piccole sono più facili da provare.
- Così nessun cliente resta prenotato in un giorno di ferie senza saperlo.
- Uno "Sposta" per Nicolas raddoppierebbe il lavoro per un caso raro.

---

## 2026-11-10 – Area riservata di Nicolas: l'agenda (Fase 1, passo 4)

**Decisione**
- Nicolas usa lo stesso "Accedi" dei clienti; il database lo riconosce dalla
  tabella `staff`, che si riempie solo dal pannello Supabase.
- L'agenda è la pagina `/agenda`: un giorno alla volta, si apre su oggi, solo da
  guardare. Tocco sull'appuntamento = telefono (si chiama col dito) ed email.
- Nicolas legge i dati dei clienti solo con la funzione `get_agenda`, non con
  regole RLS aperte su `bookings` e `customers`.
- Disdire o spostare dall'agenda, e vedere gli orari liberi: non ora (passo 5).

**Perché**
- Una sola pagina di accesso è più semplice da mantenere, e la tabella `staff`
  non si può riempire dal sito.
- Sul telefono un giorno alla volta si legge meglio di una settimana.
- Con una funzione decidiamo esattamente quali colonne escono, e la regola
  "solo lo staff" sta in un posto solo.

---

## 2026-11-09 – Nuovo listino di Nicolas

**Decisione**
- 6 servizi nuovi e la sezione "Skincare & trattamenti viso" (migrazione 9); i 14
  servizi di prima restano uguali.
- Colonna `description` facoltativa: la descrizione si vede solo nel listino, non
  nella scelta dei servizi della prenotazione, per tenerla compatta.
- Presidential Luxury Experience: durata 80 minuti (sul listino "75-80").
- Niente emoji nei titoli delle sezioni.

**Perché**
- Il calendario ha bisogno di una durata sola; con gli inizi ogni mezz'ora 75 e
  80 minuti occupano comunque 1 ora e mezza.
- Le emoji cambiano aspetto su ogni telefono e stonano con lo stile barocco nero
  e oro.

---

## 2026-11-08 – I miei appuntamenti: disdire e spostare (Fase 1, passo 3)

**Decisione**
- "I miei appuntamenti" sta nella pagina Area clienti, sotto i dati del cliente.
- Il cliente legge, disdice e sposta solo con tre funzioni del database
  (`get_my_bookings`, `cancel_booking`, `reschedule_booking`); la tabella
  `bookings` resta chiusa.
- Le regole sugli orari sono state spostate in una funzione sola,
  `check_booking_slot`, usata per prenotare e per spostare.
- Lo spostamento aggiorna la stessa prenotazione invece di disdirla e crearne
  un'altra.

**Perché:** una regola scritta in un posto solo non può andare fuori sincrono.
Aggiornare la stessa riga fa sì che il cliente non perda mai il vecchio orario
se il nuovo non va bene.

**Scartate:** leggere `bookings` con regole RLS (servirebbero regole anche su
`booking_services` e sui servizi non più attivi); una pagina separata per gli
appuntamenti (per ora sono pochi).

---

## 2026-11-08 – Si prenota solo con l'account (Fase 1, passo 2)

**Decisione**
- Il modulo "I Suoi dati" è sparito: al suo posto il passo Conferma chiede di
  accedere o registrarsi (proposta di Simona). Chi è dentro conferma con un tocco.
- Le scelte (servizi, giorno, orario) si salvano nel browser (`localStorage`) per
  un'ora quando il cliente preme Accedi o Registrati, e si ritrovano dopo
  l'accesso. Solo codici e orari, nessun dato personale.
- `create_booking` prende il cliente dal login; la prenotazione salva solo
  `customer_id`. Le colonne con nome e telefono restano, facoltative, per le
  prenotazioni inserite a mano da Nicolas (passo 5).

**Perché:** un cliente non riscrive i dati a ogni prenotazione, e nessuno può
prenotare a nome di un altro. I dati personali stanno in un posto solo.

**Da sapere:** finché le email passano dal servizio gratuito di Supabase (solo
agli indirizzi del team), chi prova il link online senza essere del team non può
registrarsi da solo: il suo account si crea dal pannello (vedi
`docs/database.md`, "Creare un cliente di prova senza email").

---

## 2026-11-07 – Login dei clienti con email e password (Fase 1, passo 1)

**Decisione**
- Il cliente entra con email e password (scelta di Simona il 2026-11-05), con
  conferma dell'email obbligatoria e recupero della password via email.
- I dati del cliente stanno in `customers`, creati da un trigger alla
  registrazione; l'email resta solo nell'account di Supabase Auth.
- Per ora il cliente non può modificare i suoi dati dal sito: si aggiungerà con
  una migrazione nuova e gli stessi controlli della registrazione.
- L'area clienti è una **pagina a sé** (`/area-clienti`), scelta da Simona dopo
  aver provato la prima versione in fondo alla pagina principale (scomoda da
  raggiungere). Il passaggio tra le pagine lo fa un piccolo router scritto da noi
  (`src/lib/router.js` e `src/components/Link.jsx`), senza librerie; se le pagine
  diventano tante si valuta React Router.

**Perché:** email e password è il metodo che i clienti conoscono già. La
conferma dell'email impedisce di registrarsi con l'indirizzo di un altro. Il
trigger fa sì che non possa esistere un cliente senza i suoi dati.

**Scartate:** per l'area clienti, un pannello che si apre sopra la pagina
(stretto per gli appuntamenti) e la sezione spostata sotto il logo (pagina
lunga). Per il login, codice di 6 cifre via email (consigliato da Claude perché senza
password) e link via email (su iPhone si apre fuori dall'icona salvata); login
con Google o Apple (più configurazione; Apple richiede un account a pagamento).

**Da sapere:** i link delle email (conferma e nuova password) sul telefono si
aprono nel browser, non nell'icona salvata sulla schermata home.

---

## 2026-11-03 – Bozza online per Nicolas, con prenotazioni vere

**Decisione**
- La bozza va online su Cloudflare Pages (gratuito) con un link `.pages.dev`,
  così Nicolas la prova dal telefono.
- Le prenotazioni si salvano davvero nel database. Una fascia in alto dice
  "Versione di prova" e chiede di usare dati di fantasia (variabile
  `VITE_TEST_VERSION`).
- Il link non compare su Google (`public/_headers`).

**Perché:** Simona ha preferito che Nicolas veda il percorso completo, compreso
l'orario che diventa occupato. Cloudflare Pages era già lo strumento scelto.

**Attenzione:** manca ancora l'informativa privacy. Il link va dato solo a
Nicolas, e le prenotazioni di prova vanno cancellate prima del lancio.

**Scartate:** modalità prova senza salvataggio (più sicura per i dati, ma meno
realistica); prova solo in locale (Nicolas non potrebbe provarla da solo).

---

## 2026-11-03 – Le prenotazioni della prova (passo 4)

**Decisione**
- Calendario e orari fatti a mano, senza librerie esterne.
- Tutte le regole (giorni, orari, mezz'ore, preavviso di 1 ora, 30 giorni,
  sovrapposizioni, ferie) le controlla il **database**, nella funzione
  `create_booking`. Il sito ripete solo i controlli sui dati del cliente, per
  dare subito un messaggio chiaro.
- La durata si arrotonda alla mezz'ora successiva (50 minuti occupano 1 ora).
- Per la prova il cliente prenota **senza account**: lascia nome, cognome,
  telefono ed email a ogni prenotazione. Registrazione e login arrivano nella
  Fase 1.
- La pagina di prenotazione resta **solo in locale, con dati di prova**, finché non
  ci sono il testo dell'informativa privacy e il login. La casella "Ho letto e
  accetto l'informativa" oggi non porta a nessun testo.

**Perché:** un calendario fatto a mano pesa poco ed è facile da capire e
modificare. Le regole nel database non si possono aggirare dal sito, e due
clienti nello stesso istante non riescono a prendere lo stesso orario. Senza
informativa non si possono raccogliere dati veri di clienti (GDPR).

**Scartate:** librerie di calendario già pronte (pesanti e difficili da adattare
allo stile barocco); controlli solo nel sito (aggirabili).

---

## 2026-11-03 – Il listino nel database Supabase

**Decisione**
- Progetto Supabase nella regione Central EU (Frankfurt), piano Free, con
  l'account di Simona.
- Due tabelle, `service_categories` e `services`, con `id` testuali leggibili.
- Il sito legge con la chiave pubblica; le regole RLS permettono solo di leggere.
- Le tabelle si creano copiando i file di `supabase/migrations/` nell'SQL Editor
  del pannello (niente Supabase CLI per ora).
  Dal 2026-12-06 le 16 migrazioni sono riunite in un file base (vedi la
  decisione "Un file base per il database").
- `src/data/services.js` è stato tolto: i prezzi stanno solo nel database.

**Perché:** i prezzi si cambiano dal pannello senza toccare il codice, ed è la base
per le prenotazioni del passo 4. Francoforte è nell'UE (GDPR) e vicina all'Italia.
L'SQL Editor non richiede programmi in più. Un solo posto per i prezzi evita
listini diversi tra sito e database.

**Scartate:** la regione Stoccolma proposta di default (va bene per il GDPR, ma
più lontana); la Supabase CLI (strumento in più da imparare, si potrà adottare se
il database cresce); tenere `services.js` come riserva.

---

## 2026-11-02 – Immagine barocca come sfondo di tutta la pagina

**Decisione**
- La versione barocca ricca del logo (colonne, statue, angeli, drappi rossi,
  leone) fa da sfondo fisso a tutta la pagina, coperta da un velo nero.
- In testata resta il logo rotondo. Cornici e fondo pagina hanno un fondo nero
  semitrasparente, i titoli fuori dalle cornici un'ombra scura.

**Perché:** Nicolas ha visto due anteprime e ha scelto questa. Il velo, i fondi
delle cornici e le ombre servono a tenere leggibili prezzi e testi.

**Da sapere:** l'immagine pesa circa 150 KB sul telefono e 290 KB sul computer.
Sul telefono se ne vede la fascia centrale. Dietro al logo si intravede di nuovo
la scritta "VELEZ LEGACY": Nicolas l'ha vista nell'anteprima.

**Scartata:** l'immagine solo in testata al posto del logo rotondo.

---

## 2026-11-02 – Stile: "Barocco classico" con il logo di Nicolas

**Decisione**
- Nicolas ha scelto la proposta A, "Barocco classico", della tavola dei mockup:
  nero e oro, Cinzel Decorative, Cinzel ed EB Garamond, listino come una carta
  con nome, puntini e prezzo.
- Al posto della scritta del nome c'è il suo logo. Le cornici barocche (con le
  volute negli angoli) sono anche attorno al listino, come ha chiesto.
- Il logo è anche l'icona del sito e della schermata home del telefono.
- Caratteri salvati nel progetto con `@fontsource`, non caricati da Google.
- I dati dei servizi stanno separati dalla grafica (oggi nel database, vedi
  `docs/database.md`).
- Ai clienti si dà del **Lei**: è il tono che Nicolas vuole per il salone.

**Perché:** è la proposta che Nicolas ha approvato. I caratteri locali evitano di
inviare a Google l'indirizzo IP dei clienti (in Germania un sito è stato sanzionato
per questo). I dati separati si potranno spostare nel database al passo 3 senza
toccare la pagina.

**Scartate:** la proposta C "Dark luxury" (scelta provvisoria di Simona prima della
risposta di Nicolas) e la prima versione a "carta di ristorante" con Cinzel e Lato.
La scelta dei servizi con il bottone "+" della proposta C potrà tornare, in stile
barocco, con la prenotazione del passo 4, se serve.

---

## 2026-11-02 – Strumenti per lavorare con l'AI

**Decisione**
- `CLAUDE.md` con le regole per Claude, che rimanda ai documenti in `docs/`.
- `docs/design.md` come guida di stile unica.
- Plugin **frontend-design** (ufficiale Anthropic) attivato per il progetto in
  `.claude/settings.json`.
- **Context7** (documentazione aggiornata delle librerie) configurato in `.mcp.json`,
  senza chiave; una chiave gratuita alza i limiti di uso, se un giorno servisse.

**Perché:** un solo posto per ogni regola, e documentazione sempre aggiornata per
React, Vite e Supabase, che cambiano spesso.

**Non adottati:** `AGENTS.md` (duplicherebbe `CLAUDE.md`; da aggiungere solo se si
usano altri assistenti AI), Figma MCP (non disegniamo in Figma), Superpowers (il
metodo piano/implementazione/revisione/rifinitura è già scritto in `CLAUDE.md`).
Caveman non è nel repository: si installa per utente, non per progetto.

---

## 2026-11-02 – Tecnologie: React + Supabase + Cloudflare Pages

**Decisione**
- **Frontend:** React, creato con Vite.
- **Database e login:** Supabase, con i dati nella regione europea (Francoforte).
- **Hosting:** Cloudflare Pages.
- **Email (dalla Fase 1):** Resend.

**Perché**
- Costo 0 € al mese con i piani gratuiti; Cloudflare Pages permette l'uso
  commerciale (il piano gratuito di Vercel no).
- Supabase usa un database relazionale (PostgreSQL): possiamo far impedire al
  database stesso due prenotazioni sovrapposte.
- Con la Row Level Security di Supabase ogni cliente vede solo i propri dati.
- React è il framework più diffuso: tanta documentazione per la manutenzione.

**Alternative scartate**
- Firebase: le email automatiche richiedono il piano a consumo, e la logica anti
  doppia prenotazione va scritta a mano.
- Next.js + Vercel: circa 20 $ al mese per l'uso commerciale, più difficile da
  imparare.

**Limiti da ricordare**
- Il piano gratuito di Supabase mette in pausa il database dopo 7 giorni senza
  attività (es. ferie). Si riattiva dal pannello; il piano Pro costa 25 $/mese.
- Il servizio email integrato di Supabase va bene solo per le prove: per i clienti
  serve un servizio esterno (Resend, gratuito fino a 100 email al giorno).

---

## 2026-11-02 – Linter: ESLint

**Decisione:** ESLint (proposto da Vite insieme a Oxlint).

**Perché:** è il più diffuso, ha più documentazione e funziona con l'estensione
ESLint già installata in VS Code.

---

## 2026-11-01 – Editor: Visual Studio Code

**Decisione:** VS Code, con Git, Node.js (versione LTS) e le estensioni Prettier ed
ESLint.

**Perché:** gratuito, già conosciuto, è lo standard per le web app.
