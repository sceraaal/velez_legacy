// Prove del lato Nicolas: agenda, blocchi, inserimento a mano, clienti,
// non presentati e sblocco.
import { test, expect } from '@playwright/test'
import {
  PASSWORD, createCustomer, createStaff, daysFromToday, insertBooking, openDays, resetDatabase, uniqueEmail,
} from './helpers.js'

async function login(page, email) {
  await page.goto('/area-clienti')
  await page.getByLabel('Email').fill(email)
  await page.getByLabel('Password', { exact: true }).fill(PASSWORD)
  await page.getByRole('group', { name: 'Accedi' }).getByRole('button', { name: 'Accedi' }).click()
}

// Va al giorno voluto nell'agenda con le frecce
async function goToDay(agenda, day) {
  const n = daysFromToday(day)
  const arrow = agenda.getByRole('button', { name: n > 0 ? 'Giorno dopo' : 'Giorno prima' })
  for (let i = 0; i < Math.abs(n); i++) await arrow.click()
}

const DAY_LABEL = (day) => {
  const d = new Date(`${day}T12:00:00Z`)
  const months = ['Gennaio','Febbraio','Marzo','Aprile','Maggio','Giugno','Luglio','Agosto','Settembre','Ottobre','Novembre','Dicembre']
  return `${d.getUTCDate()} ${months[d.getUTCMonth()]}`
}

let staffEmail
test.beforeAll(async () => {
  await resetDatabase()
})
test.beforeEach(async ({}, testInfo) => {
  staffEmail = uniqueEmail(testInfo, 'nicolas')
  await createStaff(staffEmail)
})

test('un cliente non entra nell\'agenda', async ({ page }, testInfo) => {
  const email = uniqueEmail(testInfo, 'curioso')
  await createCustomer({ email })
  await login(page, email)
  await expect(page.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()
  await page.goto('/agenda')
  await expect(page.getByRole('heading', { name: 'Pagina riservata' })).toBeVisible()
})

test('agenda: vede l\'appuntamento con i dati del cliente e lo disdice', async ({ page }, testInfo) => {
  const email = uniqueEmail(testInfo, 'cliente')
  const user = await createCustomer({ email, firstName: 'Carlo', lastName: 'Neri', phone: '3337654321' })
  const [day] = openDays(1, 1)
  await insertBooking({ customerId: user.id, day, time: '11:00' })

  await login(page, staffEmail)
  await expect(page).toHaveURL(/\/agenda/)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  await goToDay(agenda, day)
  const card = agenda.getByRole('button', { name: /11:00–11:30 Carlo Neri/ })
  await expect(card).toBeVisible()
  await card.click()
  await expect(agenda.getByRole('link', { name: '3337654321' })).toHaveAttribute('href', /tel:/)
  await expect(agenda.getByRole('link', { name: email })).toHaveAttribute('href', /mailto:/)
  await agenda.getByRole('button', { name: 'Disdici' }).click()
  await agenda.getByRole('group', { name: 'Conferma la disdetta' }).getByRole('button', { name: /Sì/ }).click()
  await expect(agenda.getByRole('button', { name: /Carlo Neri/ })).toHaveCount(0)
})

test('blocchi: un giorno bloccato sparisce dal calendario dei clienti', async ({ page }, testInfo) => {
  const days = openDays(1, 3)
  const day = days[2]
  await login(page, staffEmail)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  await agenda.getByRole('button', { name: 'Blocchi' }).click()
  await agenda.getByLabel('Dal').fill(day)
  await agenda.getByLabel('Al (compreso)').fill(day)
  await agenda.getByLabel('Nota (facoltativa)').fill('ferie di prova')
  await agenda.getByRole('button', { name: 'Blocca' }).click()
  await expect(agenda.getByText('ferie di prova')).toBeVisible()
  await testInfo.attach('blocchi', { body: await page.screenshot({ fullPage: true }), contentType: 'image/png' })

  // Il calendario del sito (lo vede chiunque) non offre più quel giorno
  await page.goto('/')
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  const calendar = page.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Il giorno' })
  await expect(calendar.getByRole('button', { name: DAY_LABEL(day), exact: true })).toBeDisabled()
  await expect(calendar.getByRole('button', { name: DAY_LABEL(days[1]), exact: true })).toBeEnabled()

  // Tolto il blocco, torna prenotabile
  await page.goto('/agenda')
  await agenda.getByRole('button', { name: 'Blocchi' }).click()
  await agenda.getByRole('button', { name: 'Togli' }).click()
  await agenda.getByRole('button', { name: 'Sì, togli' }).click()
  await expect(agenda.getByText('Nessun blocco in programma.')).toBeVisible()
  await page.goto('/')
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  await expect(calendar.getByRole('button', { name: DAY_LABEL(day), exact: true })).toBeEnabled()
})

test('blocchi: non blocca un giorno con appuntamenti e dice chi c\'è', async ({ page }, testInfo) => {
  const user = await createCustomer({ email: uniqueEmail(testInfo, 'ferie'), firstName: 'Paolo', lastName: 'Gialli' })
  const day = openDays(1, 4)[3]
  await insertBooking({ customerId: user.id, day, time: '09:00' })
  await login(page, staffEmail)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  await agenda.getByRole('button', { name: 'Blocchi' }).click()
  await agenda.getByLabel('Dal').fill(day)
  await agenda.getByLabel('Al (compreso)').fill(day)
  await agenda.getByRole('button', { name: 'Blocca' }).click()
  await expect(agenda.getByRole('alert')).toContainText('Paolo Gialli')
})

test('inserimento a mano di un cliente nuovo, poi nell\'elenco clienti', async ({ page }) => {
  await login(page, staffEmail)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  await agenda.getByRole('button', { name: '+ Nuovo appuntamento' }).click()
  const cliente = agenda.getByRole('group', { name: 'Cliente' })
  await cliente.getByRole('button', { name: 'Nuovo' }).click()
  await cliente.getByLabel('Nome', { exact: true }).fill('giulia')
  await cliente.getByLabel('Cognome').fill('bianchi')
  await cliente.getByLabel('Telefono (facoltativo)').fill('333 999 8888')
  await agenda.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  await agenda.getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').last().click()
  await agenda.getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await agenda.getByRole('button', { name: 'Salva', exact: true }).click()
  await expect(agenda.getByRole('heading', { name: 'Nuovo appuntamento' })).toHaveCount(0)

  await agenda.getByRole('button', { name: 'Clienti' }).click()
  await agenda.getByRole('searchbox').fill('999')
  await expect(agenda.getByRole('button', { name: /Bianchi Giulia/ })).toBeVisible()
})

test('non presentati: al secondo il cliente non prenota più, poi Nicolas lo sblocca', async ({ page, browser }, testInfo) => {
  const email = uniqueEmail(testInfo, 'assente')
  const user = await createCustomer({ email, firstName: 'Dario', lastName: 'Assenti' })
  const [ieri, primaDiIeri] = openDays(-1, 2)
  await insertBooking({ customerId: user.id, day: ieri, time: '10:00' })
  await insertBooking({ customerId: user.id, day: primaDiIeri, time: '10:00' })

  await login(page, staffEmail)
  // Aspetta che il login sia finito prima di muoversi nell'agenda
  await expect(page).toHaveURL(/\/agenda/)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  for (const day of [ieri, primaDiIeri]) {
    await agenda.getByRole('button', { name: 'Oggi' }).click()
    await goToDay(agenda, day)
    await agenda.getByRole('button', { name: /Dario Assenti/ }).click()
    await agenda.getByRole('button', { name: 'Non presentato' }).click()
    await agenda.getByRole('group', { name: 'Conferma: cliente non presentato' }).getByRole('button', { name: /Sì/ }).click()
    await expect(agenda.getByRole('button', { name: 'Annulla' })).toBeVisible()
  }
  await testInfo.attach('agenda-non-presentato', { body: await page.screenshot({ fullPage: true }), contentType: 'image/png' })

  // Il cliente, dal suo telefono, non può più prenotare online
  const customer = await browser.newPage()
  await login(customer, email)
  await expect(customer.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()
  await customer.goto('/')
  await customer.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  await customer.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').first().click()
  await customer.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await expect(customer.getByText('Al momento non è possibile prenotare online.')).toBeVisible()

  // Nicolas lo sblocca dalla scheda cliente
  await page.goto('/agenda')
  await agenda.getByRole('button', { name: 'Clienti' }).click()
  await agenda.getByRole('button', { name: /Assenti Dario/ }).click()
  await agenda.getByRole('button', { name: 'Sblocca' }).click()
  await expect(agenda.getByText('Cliente sbloccato')).toBeVisible()

  await customer.reload()
  await customer.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  await customer.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').first().click()
  await customer.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await expect(customer.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Conferma' }).getByRole('button', { name: /Conferm/ })).toBeVisible()
  await customer.close()
})
