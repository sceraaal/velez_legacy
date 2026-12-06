# Prove automatiche del sito (Playwright)

Queste prove aprono il sito in un browser "finto" e fanno da sole quello che
farebbero un cliente e Nicolas: registrarsi, prenotare, spostare, disdire,
bloccare un giorno, segnare un non presentato... e controllano che tutto vada
come previsto. Le stesse prove girano tre volte, con tre "travestimenti":
iPhone, Android e computer.

**Non toccano mai il sito vero né il database vero.** Girano su una copia di
Supabase che vive sul tuo computer (dentro Docker), con dati inventati, e
nessuna email parte davvero:

- le email di Supabase (conferma dell'indirizzo, password dimenticata) finiscono
  in **Mailpit**, una casella finta: http://127.0.0.1:54324
- le email delle prenotazioni (quelle che online manda Resend) finiscono come
  file in `test-results/email/`, grazie a un **finto Resend**
  (`strumenti/finto-resend.mjs`).

`helpers.js` si rifiuta di partire se l'indirizzo di Supabase non è quello
locale, e **cancella tutti i dati della copia locale** a ogni giro.

## Cosa provano

| File | Cosa |
| --- | --- |
| `cliente.spec.js` | listino, calendario (domenica e lunedì chiusi), errori del modulo, registrazione con email di conferma, prenotazione, spostare e disdire, orario preso da un altro nel frattempo, password dimenticata |
| `nicolas.spec.js` | agenda riservata, scheda cliente, disdetta, blocchi (e il giorno che sparisce per i clienti), inserimento a mano, elenco clienti, non presentati e sblocco |
| `email.spec.js` | testo e destinatari delle email: conferma, spostamento, disdetta, "Nicolas ha fissato/annullato", promemoria (una volta sola), **nessuna** email per appuntamenti passati e clienti senza account |
| `aspetto.spec.js` | una foto di ogni pagina per dispositivo, niente che esce dallo schermo, nessun errore nella console, accessibilità (axe) |

## Cosa serve (una volta sola)

1. **Docker Desktop** installato e aperto (gratuito per uso personale):
   https://www.docker.com/products/docker-desktop/
2. Nella cartella del progetto:

   ```bash
   npm install
   npx playwright install chromium
   ```

## Come si lanciano

Servono **due terminali** aperti nella cartella del progetto.

**Terminale 1**: accende la copia locale di Supabase e la funzione delle email.

```bash
npx supabase start
npx supabase functions serve --env-file tests/e2e/funzioni.env
```

La prima volta `supabase start` scarica parecchi file (qualche minuto). Crea
il database dal file base (`supabase/migrations/`), carica il listino
(`supabase/seed.sql`) e i segreti finti (`supabase/seed-solo-locale.sql`).
Il secondo comando resta acceso: lascialo lì.

**Terminale 2**: le prove.

```bash
npm run test:e2e
```

Playwright avvia da solo il sito (porta 5174) e il finto Resend (porta 4010).
Ci vogliono circa 3 minuti. Per una parte sola:

```bash
npm run test:e2e -- --project=iphone            # solo il "travestimento" iPhone
npm run test:e2e -- nicolas                     # solo le prove di Nicolas
npm run test:e2e -- -g "password dimenticata"   # solo le prove con quel nome
```

## Dove guardare i risultati

- Resoconto completo (si apre nel browser):
  `npx playwright show-report test-results/e2e-report`
- Foto delle pagine: `test-results/foto/iphone/`, `.../android/`, `.../computer/`,
  con accanto `*-accessibilita.json` (problemi minori di accessibilità;
  quelli gravi fanno fallire la prova).
- Se una prova fallisce, in `test-results/e2e/<nome-prova>/` c'è la foto del
  momento dell'errore e `error-context.md` con la pagina com'era.

La cartella `test-results` non va su GitHub (è in `.gitignore`).

Alla fine: `Ctrl+C` nel terminale 1 e poi `npx supabase stop`.

## Se qualcosa non va

- **"Cannot connect to the Docker daemon"**: Docker Desktop non è aperto.
- **Le prove delle email aspettano e falliscono**: il comando
  `functions serve` del terminale 1 non è acceso.
- **Dati strani rimasti da un giro interrotto**: `npx supabase db reset` rifà il
  database locale da zero (solo quello locale).
- **Dopo una migrazione nuova**: `npx supabase db reset`, così la copia locale
  la prende.

## Limiti (cosa queste prove non sostituiscono)

- L'"iPhone" qui è Chrome con le misure dell'iPhone, **non Safari**: una prova
  veloce su un iPhone vero resta utile (soprattutto lo sfondo e l'icona sulla
  schermata Home).
- Le email sono controllate nel testo, non in come le mostrano Gmail o Outlook.
- Non dicono se a Nicolas e ai clienti l'app piace e risulta comoda.
