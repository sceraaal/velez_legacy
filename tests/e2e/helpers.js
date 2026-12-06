// Strumenti comuni alle prove: account di prova, email finte, pulizia.
// Tutto passa dalla copia LOCALE di Supabase, mai dal database vero.
import { execSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { createClient } from '@supabase/supabase-js'
import { expect } from '@playwright/test'
import { SUPABASE_URL, LOCAL_PUBLISHABLE_KEY } from './playwright.config.js'

// Chiave segreta della copia locale (permette tutto, serve per preparare i dati
// di prova). Non è scritta qui: la chiediamo a "npx supabase status", che la
// mostra solo per la copia sul computer. Non è mai la chiave del progetto online.
const LOCAL_SECRET_KEY = process.env.E2E_SECRET_KEY ?? readLocalSecretKey()

function readLocalSecretKey() {
  let output = ''
  try {
    output = execSync('npx supabase status -o env', {
      cwd: path.resolve(import.meta.dirname, '../..'), encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    })
  } catch {
    // supabase status esce con errore se la copia locale è spenta
  }
  const match = output.match(/^SECRET_KEY="?([^"\n]+)"?$/m)
  if (!match) throw new Error('Copia locale di Supabase spenta? Lancia prima: npx supabase start')
  return match[1]
}

const MAILPIT_URL = 'http://127.0.0.1:54324'
// Dove il finto Resend (strumenti/finto-resend.mjs) salva le email delle prenotazioni
const SENT_EMAIL_DIR = path.resolve(import.meta.dirname, '../../test-results/email')
export const NICOLAS_EMAIL = 'nicovelez97@gmail.com'

// Sicurezza: se qualcuno cambiasse l'indirizzo, ci fermiamo subito
if (!/^http:\/\/(127\.0\.0\.1|localhost):/.test(SUPABASE_URL)) {
  throw new Error('Le prove girano solo sulla copia locale di Supabase.')
}

export const admin = createClient(SUPABASE_URL, LOCAL_SECRET_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
})

export const PASSWORD = 'Prova-1234'

// Un indirizzo email diverso per ogni prova e ogni "travestimento"
export function uniqueEmail(testInfo, label) {
  return `${label}-${testInfo.project.name}-${Date.now()}@prova.local`
}

// Cliente con account già confermato, creato direttamente (senza modulo)
export async function createCustomer({ email, firstName = 'Mario', lastName = 'Rossi', phone = '3331234567' }) {
  const { data, error } = await admin.auth.admin.createUser({
    email,
    password: PASSWORD,
    email_confirm: true,
    user_metadata: { first_name: firstName, last_name: lastName, phone, privacy_accepted: true },
  })
  if (error) throw error
  return data.user
}

// L'account di Nicolas di prova: senza profilo cliente, con la riga in staff
export async function createStaff(email) {
  const { data, error } = await admin.auth.admin.createUser({ email, password: PASSWORD, email_confirm: true })
  if (error) throw error
  const { error: staffError } = await admin.from('staff').insert({ user_id: data.user.id })
  if (staffError) throw staffError
  return data.user
}

// Collegamento a Supabase con l'accesso di un account di prova (come farebbe il sito)
export async function signedInClient(email) {
  const client = createClient(SUPABASE_URL, LOCAL_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
  const { error } = await client.auth.signInWithPassword({ email, password: PASSWORD })
  if (error) throw error
  return client
}

// Prenotazione fatta "da un altro cliente", senza passare dal sito
export async function bookAs(email, serviceIds, startsAt) {
  const client = await signedInClient(email)
  const { data, error } = await client.rpc('create_booking', { p_service_ids: serviceIds, p_starts_at: startsAt })
  if (error) throw error
  return data
}

// Svuota i dati di prova (prenotazioni, clienti, blocchi, account)
export async function resetDatabase() {
  for (const table of ['booking_services', 'bookings', 'walk_in_customers', 'blocked_periods']) {
    const column = table === 'booking_services' ? 'booking_id' : 'id'
    const { error } = await admin.from(table).delete().not(column, 'is', null)
    if (error) throw error
  }
  const { data, error } = await admin.auth.admin.listUsers({ perPage: 1000 })
  if (error) throw error
  for (const user of data.users) await admin.auth.admin.deleteUser(user.id)
  await fetch(`${MAILPIT_URL}/api/v1/messages`, { method: 'DELETE' })
  clearSentEmails()
}

// ---- Email delle prenotazioni (quelle che online partono con Resend) ----

export function clearSentEmails() {
  fs.rmSync(SENT_EMAIL_DIR, { recursive: true, force: true })
  fs.mkdirSync(SENT_EMAIL_DIR, { recursive: true })
}

// Tutte le email "spedite" finora: [{ to, subject, text, html, ... }]
export function sentEmails() {
  if (!fs.existsSync(SENT_EMAIL_DIR)) return []
  return fs.readdirSync(SENT_EMAIL_DIR).sort()
    .map((file) => JSON.parse(fs.readFileSync(path.join(SENT_EMAIL_DIR, file), 'utf8')))
}

// Aspetta l'email per un indirizzo con un certo oggetto e la restituisce
export async function waitForSentEmail(to, subjectPart) {
  const find = () => sentEmails().find((m) => m.to === to && m.subject.includes(subjectPart))
  await expect.poll(() => Boolean(find()), { timeout: 20_000, message: `email "${subjectPart}" per ${to}` }).toBe(true)
  return find()
}

// Le email arrivate a un indirizzo (dopo qualche secondo di attesa)
export async function emailsTo(to, waitMs = 4000) {
  await new Promise((resolve) => setTimeout(resolve, waitMs))
  return sentEmails().filter((m) => m.to === to)
}

// Aspetta l'email (di Supabase Auth) per un indirizzo e ne restituisce il testo HTML
export async function waitForEmail(to, subjectPart) {
  let found
  await expect
    .poll(
      async () => {
        const response = await fetch(`${MAILPIT_URL}/api/v1/search?query=${encodeURIComponent(`to:"${to}"`)}`)
        const { messages = [] } = await response.json()
        found = messages.find((m) => m.Subject.includes(subjectPart))
        return Boolean(found)
      },
      { timeout: 20_000, message: `email "${subjectPart}" per ${to}` },
    )
    .toBe(true)
  const message = await (await fetch(`${MAILPIT_URL}/api/v1/message/${found.ID}`)).json()
  return message
}

// Il link principale di un'email di Supabase Auth (conferma o nuova password)
export function linkIn(message) {
  const match = message.HTML.match(/href="([^"]*\/auth\/v1\/verify[^"]*)"/)
  if (!match) throw new Error('Nessun link di verifica nell\'email')
  return match[1].replaceAll('&amp;', '&')
}

// Il primo giorno prenotabile nel calendario, e il suo pulsante
export async function firstAvailableDay(page) {
  const booking = page.getByRole('region', { name: 'Prenota' })
  const day = booking.getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').first()
  await expect(day).toBeVisible()
  return day
}

// --- Date in ora italiana ----------------------------------------------------

function romeOffsetMinutes(date) {
  const inRome = Date.parse(date.toLocaleString('en-US', { timeZone: 'Europe/Rome' }))
  const inUtc = Date.parse(date.toLocaleString('en-US', { timeZone: 'UTC' }))
  return (inRome - inUtc) / 60000
}

// Oggi a Roma, come 'AAAA-MM-GG'
export function romeToday() {
  return new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Rome' })
}

export function addDays(day, n) {
  const d = new Date(`${day}T12:00:00Z`)
  d.setUTCDate(d.getUTCDate() + n)
  return d.toISOString().slice(0, 10)
}

// Giorno + ora italiana → istante ISO (per il database)
export function romeISO(day, time) {
  const guess = new Date(`${day}T${time}:00Z`)
  return new Date(guess.getTime() - romeOffsetMinutes(guess) * 60000).toISOString()
}

// I giorni di apertura (martedì–sabato) a partire da oggi, avanti (+1) o indietro (-1)
export function openDays(direction, count) {
  const days = []
  let day = romeToday()
  while (days.length < count) {
    day = addDays(day, direction)
    const weekday = new Date(`${day}T12:00:00Z`).getUTCDay()
    if (weekday >= 2 && weekday <= 6) days.push(day)
  }
  return days
}

// Quanti giorni tra oggi e un giorno (negativo = passato)
export function daysFromToday(day) {
  return Math.round((Date.parse(`${day}T12:00:00Z`) - Date.parse(`${romeToday()}T12:00:00Z`)) / 86400000)
}

// Un appuntamento inserito direttamente nel database (es. nel passato)
export async function insertBooking({ customerId, day, time, serviceId = 'taglio-barber', minutes = 30 }) {
  const startsAt = romeISO(day, time)
  const endsAt = new Date(Date.parse(startsAt) + Math.ceil(minutes / 30) * 30 * 60000).toISOString()
  const { data, error } = await admin.from('bookings')
    .insert({ starts_at: startsAt, ends_at: endsAt, customer_id: customerId }).select('id').single()
  if (error) throw error
  const { error: e2 } = await admin.from('booking_services')
    .insert({ booking_id: data.id, service_id: serviceId, price: 18, duration_minutes: minutes })
  if (e2) throw e2
  return data.id
}
