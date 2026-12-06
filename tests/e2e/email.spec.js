// Prove delle email delle prenotazioni (Edge Function booking-email).
// Qui non serve il browser: le azioni passano dalle stesse funzioni del
// database che usa il sito, e le email le raccoglie il finto Resend.
import { test, expect } from '@playwright/test'
import {
  NICOLAS_EMAIL, admin, createCustomer, createStaff, emailsTo, openDays,
  resetDatabase, romeISO, signedInClient, uniqueEmail, waitForSentEmail,
} from './helpers.js'

// Data in italiano come la scrive l'email, es. "martedì 8 dicembre 2026"
const italianDate = (iso) =>
  new Date(iso).toLocaleDateString('it-IT', {
    weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Europe/Rome',
  })

// Nessun pezzo "rotto" nel testo (dati mancanti o conti sbagliati)
function expectCleanEmail(email) {
  for (const part of [email.subject, email.text, email.html]) {
    expect(part).not.toMatch(/\bundefined\b|\bnull\b|\bNaN\b|\[object/)
  }
}

test.beforeAll(async () => {
  await resetDatabase()
})

test('il cliente prenota: conferma al cliente e avviso a Nicolas', async ({}, testInfo) => {
  const email = uniqueEmail(testInfo, 'conferma')
  await createCustomer({ email, firstName: 'Elena', lastName: 'Russo' })
  const [day] = openDays(1, 1)
  const startsAt = romeISO(day, '10:00')
  const client = await signedInClient(email)
  const { error } = await client.rpc('create_booking', {
    p_service_ids: ['taglio-barber', 'rasatura-tradizionale'], p_starts_at: startsAt,
  })
  expect(error).toBeNull()

  const mail = await waitForSentEmail(email, 'Appuntamento confermato')
  expectCleanEmail(mail)
  expect(mail.text).toContain('Gentile Elena')
  expect(mail.text).toContain(`${italianDate(startsAt)} alle 10:00`)
  expect(mail.text).toContain('Totale: €')
  expect(mail.text).toContain('https://velezlegacybarber.it/area-clienti')
  expect(mail.reply_to).toBe(NICOLAS_EMAIL)

  const notice = await waitForSentEmail(NICOLAS_EMAIL, 'Nuova prenotazione: Elena Russo')
  expectCleanEmail(notice)
  expect(notice.reply_to).toBe(email)
})

test('il cliente sposta e poi disdice: email a lui e a Nicolas', async ({}, testInfo) => {
  const email = uniqueEmail(testInfo, 'sposta')
  await createCustomer({ email, firstName: 'Luca', lastName: 'Moretti' })
  const [day1, day2] = openDays(1, 2)
  const client = await signedInClient(email)
  const { data: booking } = await client.rpc('create_booking', {
    p_service_ids: ['taglio-barber'], p_starts_at: romeISO(day1, '15:00'),
  })
  await waitForSentEmail(email, 'Appuntamento confermato')

  const newStart = romeISO(day2, '16:30')
  const { error: moveError } = await client.rpc('reschedule_booking', { p_booking_id: booking.id, p_starts_at: newStart })
  expect(moveError).toBeNull()
  const moved = await waitForSentEmail(email, 'Appuntamento spostato')
  expectCleanEmail(moved)
  expect(moved.text).toContain(`${italianDate(newStart)} alle 16:30`)
  await waitForSentEmail(NICOLAS_EMAIL, 'Appuntamento spostato: Luca Moretti')

  const { error: cancelError } = await client.rpc('cancel_booking', { p_booking_id: booking.id })
  expect(cancelError).toBeNull()
  expectCleanEmail(await waitForSentEmail(email, 'Disdetta registrata'))
  await waitForSentEmail(NICOLAS_EMAIL, 'Disdetta: Luca Moretti')
})

test('Nicolas fissa e poi annulla: email solo al cliente', async ({}, testInfo) => {
  const staffEmail = uniqueEmail(testInfo, 'nicolas')
  await createStaff(staffEmail)
  const email = uniqueEmail(testInfo, 'fissato')
  const user = await createCustomer({ email, firstName: 'Sara', lastName: 'Gallo' })
  const [day] = openDays(1, 3).slice(-1)
  const nicolas = await signedInClient(staffEmail)
  const { data: bookingId, error } = await nicolas.rpc('staff_create_booking', {
    p_kind: 'account', p_customer_id: user.id, p_first_name: null, p_last_name: null, p_phone: null,
    p_service_ids: ['taglio-barber'], p_starts_at: romeISO(day, '12:00'),
  })
  expect(error).toBeNull()
  expectCleanEmail(await waitForSentEmail(email, 'Appuntamento fissato'))

  const { error: cancelError } = await nicolas.rpc('staff_cancel_booking', { p_booking_id: bookingId })
  expect(cancelError).toBeNull()
  expectCleanEmail(await waitForSentEmail(email, 'Appuntamento annullato'))

  // Nicolas non riceve avvisi per quello che fa lui stesso
  const toNicolas = (await emailsTo(NICOLAS_EMAIL)).filter((m) => m.subject.includes('Sara Gallo'))
  expect(toNicolas).toHaveLength(0)
})

test('nessuna email per appuntamenti passati e per clienti senza account', async ({}, testInfo) => {
  const staffEmail = uniqueEmail(testInfo, 'nicolas')
  await createStaff(staffEmail)
  const email = uniqueEmail(testInfo, 'passato')
  const user = await createCustomer({ email, firstName: 'Ugo', lastName: 'Ferri' })
  const nicolas = await signedInClient(staffEmail)

  // Appuntamento di ieri segnato a mano da Nicolas (la migrazione 17)
  const [past] = openDays(-1, 1)
  const { error: pastError } = await nicolas.rpc('staff_create_booking', {
    p_kind: 'account', p_customer_id: user.id, p_first_name: null, p_last_name: null, p_phone: null,
    p_service_ids: ['taglio-barber'], p_starts_at: romeISO(past, '09:00'),
  })
  expect(pastError).toBeNull()

  // Cliente senza account, inserito a mano: non ha email
  const [future] = openDays(1, 4).slice(-1)
  const { error: walkInError } = await nicolas.rpc('staff_create_booking', {
    p_kind: 'new', p_customer_id: null, p_first_name: 'Pino', p_last_name: 'Senza', p_phone: '3330001111',
    p_service_ids: ['taglio-barber'], p_starts_at: romeISO(future, '09:00'),
  })
  expect(walkInError).toBeNull()

  expect(await emailsTo(email)).toHaveLength(0)
  const toNicolas = sentAbout(await emailsTo(NICOLAS_EMAIL, 0), ['Ugo Ferri', 'Pino Senza'])
  expect(toNicolas).toHaveLength(0)
})

test('promemoria: il giorno prima e due ore prima, una volta sola', async ({}, testInfo) => {
  const email = uniqueEmail(testInfo, 'promemoria')
  const user = await createCustomer({ email, firstName: 'Irene', lastName: 'Costa' })
  // Due appuntamenti: uno fra un'ora e mezza, uno fra 20 ore.
  // Chi prenota a meno di 24 ore non riceve il promemoria (ha appena avuto la
  // conferma): per provarli facciamo finta che siano stati presi giorni fa.
  const soon = await insertAt(user.id, 90)
  const later = await insertAt(user.id, 20 * 60)
  await admin.from('bookings').update({ reminder_2h_done_at: null }).eq('id', soon)
  await admin.from('bookings').update({ reminder_24h_done_at: null, reminder_2h_done_at: null }).eq('id', later)

  // È la funzione che il database lancia da solo ogni 15 minuti
  const { error } = await admin.rpc('send_due_reminders')
  expect(error).toBeNull()
  const today = await waitForSentEmail(email, 'Promemoria: il Suo appuntamento di oggi alle')
  expectCleanEmail(today)
  expect(today.text).toContain('Gentile Irene')
  expectCleanEmail(await waitForSentEmail(email, 'Promemoria: il Suo appuntamento di domani'))

  // Seconda passata: niente doppioni
  await admin.rpc('send_due_reminders')
  await emailsTo(email)
  expect(await countReminders(email)).toBe(2)
})

test('chi prenota per fra poche ore non riceve promemoria', async ({}, testInfo) => {
  const email = uniqueEmail(testInfo, 'ultimo-minuto')
  const user = await createCustomer({ email })
  await insertAt(user.id, 150)
  await admin.rpc('send_due_reminders')
  await emailsTo(email)
  expect(await countReminders(email)).toBe(0)
})

async function countReminders(email) {
  return (await emailsTo(email, 0)).filter((m) => m.subject.startsWith('Promemoria')).length
}

function sentAbout(emails, names) {
  return emails.filter((m) => names.some((name) => m.subject.includes(name)))
}

// Appuntamento fra "minutes" minuti (anche fuori orario): serve per i promemoria
async function insertAt(customerId, minutes) {
  const start = new Date(Date.now() + minutes * 60000)
  start.setSeconds(0, 0)
  const { data, error } = await admin.from('bookings')
    .insert({ starts_at: start.toISOString(), ends_at: new Date(start.getTime() + 30 * 60000).toISOString(), customer_id: customerId })
    .select('id').single()
  if (error) throw error
  const { error: e2 } = await admin.from('booking_services')
    .insert({ booking_id: data.id, service_id: 'taglio-barber', price: 18, duration_minutes: 30 })
  if (e2) throw e2
  return data.id
}
