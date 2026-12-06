// Prove automatiche del sito con Playwright (vedi tests/e2e/LEGGIMI.md).
// Girano SOLO contro la copia locale di Supabase (npx supabase start):
// helpers.js si rifiuta di partire con un indirizzo diverso.
import { defineConfig, devices } from '@playwright/test'

export const SUPABASE_URL = 'http://127.0.0.1:54321'
// Chiave pubblica della copia locale: è la stessa per tutti i progetti locali
export const LOCAL_PUBLISHABLE_KEY = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'
const PORT = 5174

export default defineConfig({
  testDir: '.',
  // Le prove usano lo stesso database: una alla volta, nell'ordine scritto
  workers: 1,
  fullyParallel: false,
  timeout: 60_000,
  expect: { timeout: 10_000 },
  reporter: [['list'], ['html', { outputFolder: '../../test-results/e2e-report', open: 'never' }]],
  outputDir: '../../test-results/e2e',
  use: {
    baseURL: `http://localhost:${PORT}`,
    locale: 'it-IT',
    timezoneId: 'Europe/Rome',
    screenshot: 'only-on-failure',
    trace: 'off',
  },
  // Tre "travestimenti": telefono iPhone, telefono Android, computer.
  // Attenzione: l'iPhone qui è Chrome con le misure dell'iPhone, non Safari.
  projects: [
    // Le prove delle email non usano lo schermo: basta farle una volta (computer)
    { name: 'iphone', use: { ...devices['iPhone 13'], browserName: 'chromium' }, testIgnore: /email\.spec/ },
    { name: 'android', use: { ...devices['Pixel 7'] }, testIgnore: /email\.spec/ },
    { name: 'computer', use: { ...devices['Desktop Chrome'], viewport: { width: 1366, height: 900 } } },
  ],
  // Avvia il sito collegato alla copia LOCALE di Supabase. Queste variabili
  // hanno la precedenza su .env.local, quindi il database vero non si tocca.
  webServer: [
    {
      command: `npx vite --port ${PORT} --strictPort`,
      cwd: '../..',
      url: `http://localhost:${PORT}`,
      reuseExistingServer: true,
      env: {
        VITE_SUPABASE_URL: SUPABASE_URL,
        VITE_SUPABASE_PUBLISHABLE_KEY: LOCAL_PUBLISHABLE_KEY,
        VITE_TEST_VERSION: '',
      },
    },
    // Il finto Resend: raccoglie le email delle prenotazioni in test-results/email
    {
      command: 'node strumenti/finto-resend.mjs',
      url: 'http://127.0.0.1:4010',
      reuseExistingServer: true,
    },
  ],
})
