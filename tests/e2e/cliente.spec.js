// Prove del lato cliente: listino, registrazione, accesso, prenotazione,
// "I miei appuntamenti" (spostare e disdire), password dimenticata.
import { test, expect } from '@playwright/test'
import {
  PASSWORD, bookAs, createCustomer, firstAvailableDay, linkIn, resetDatabase, uniqueEmail, waitForEmail,
} from './helpers.js'

test.beforeAll(resetDatabase)

test('il listino mostra 6 sezioni e 22 servizi, i tecnici "da"', async ({ page }) => {
  await page.goto('/')
  const listino = page.getByRole('region', { name: 'Il Listino' })
  await expect(listino.getByRole('heading', { level: 3 })).toHaveCount(6)
  await expect(listino.getByRole('listitem')).toHaveCount(22)
  await expect(listino.getByRole('listitem').filter({ hasText: 'Colorazione Uomo' })).toContainText('da €20')
  await expect(listino.getByRole('listitem').filter({ hasText: 'Colorazione Uomo' })).toContainText('consulenza in salone')
})

test('il calendario: domenica e lunedì chiusi, 30 giorni', async ({ page }) => {
  await page.goto('/')
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  const days = page.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Il giorno' }).getByRole('button')
  const count = await days.count()
  expect(count).toBeGreaterThanOrEqual(30)
  expect(count).toBeLessThanOrEqual(32)
  // Ogni domenica e lunedì è disattivato
  for (let i = 0; i < count; i++) {
    const label = await days.nth(i).getAttribute('aria-label')
    const [d, monthName] = label.split(' ')
    const months = ['Gennaio','Febbraio','Marzo','Aprile','Maggio','Giugno','Luglio','Agosto','Settembre','Ottobre','Novembre','Dicembre']
    const now = new Date()
    let year = now.getFullYear()
    const month = months.indexOf(monthName)
    if (month < now.getMonth()) year += 1
    const weekday = new Date(year, month, Number(d)).getDay()
    if (weekday === 0 || weekday === 1) await expect(days.nth(i), label).toBeDisabled()
  }
})

test('il modulo di registrazione segnala gli errori', async ({ page }) => {
  await page.goto('/area-clienti#registrati')
  const form = page.getByRole('group', { name: 'Registrati' })
  await form.getByRole('button', { name: 'Crea il mio account' }).click()
  await expect(form.getByText(/nome/i).first()).toBeVisible()
  await form.getByLabel('Nome', { exact: true }).fill('Mario')
  await form.getByLabel('Cognome').fill('Rossi')
  await form.getByLabel('Telefono').fill('12ab')
  await form.getByLabel('Email').fill('non-una-email')
  await form.getByLabel('Password', { exact: true }).fill('corta')
  await form.getByRole('button', { name: 'Crea il mio account' }).click()
  const text = await form.innerText()
  expect(text).toMatch(/telefono/i)
  expect(text).toMatch(/email/i)
  expect(text).toMatch(/8 caratteri/i)
  expect(text).toMatch(/informativa/i)
})

test('scelta → registrazione → email di conferma → prenotazione confermata', async ({ page }, testInfo) => {
  const email = uniqueEmail(testInfo, 'nuovo')
  await page.goto('/')
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  await page.getByRole('checkbox', { name: /^Patch Occhi €3/ }).check()
  const booking = page.getByRole('region', { name: 'Prenota' })
  await expect(page.getByRole('button', { name: /2 servizi · 40 minuti/ })).toContainText('€21')
  await (await firstAvailableDay(page)).click()
  await booking.getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await booking.getByRole('group', { name: 'Conferma' }).getByRole('button', { name: 'Registrati' }).click()

  await expect(page).toHaveURL(/area-clienti#registrati/)
  const form = page.getByRole('group', { name: 'Registrati' })
  await form.getByLabel('Nome', { exact: true }).fill('anna maria')
  await form.getByLabel('Cognome').fill("d'angelo")
  await form.getByLabel('Telefono').fill('+39 333 1234567')
  await form.getByLabel('Email').fill(email)
  await form.getByLabel('Password', { exact: true }).fill(PASSWORD)
  await form.getByRole('checkbox').check()
  await form.getByRole('button', { name: 'Crea il mio account' }).click()
  await expect(page.getByText(`Le abbiamo inviato un'email a ${email}`)).toBeVisible()

  const message = await waitForEmail(email, 'Confermi il Suo indirizzo email')
  await page.goto(linkIn(message))
  // Torna al sito con le scelte già fatte, e con l'accesso fatto
  const confirm = page.getByRole('region', { name: 'Prenota' }).getByRole('group', { name: 'Conferma' })
  await expect(confirm.getByRole('button', { name: /Conferm/ })).toBeVisible()
  await confirm.getByRole('button', { name: /Conferm/ }).click()
  await expect(page.getByRole('heading', { name: 'Appuntamento confermato' })).toBeVisible()
  await expect(page.getByRole('region', { name: 'Prenota' })).toContainText('Anna Maria')
  await expect(page.getByRole('region', { name: 'Prenota' })).toContainText('€21')
})

// Accesso dal modulo dell'area clienti
async function login(page, email, password = PASSWORD) {
  await page.goto('/area-clienti')
  await page.getByLabel('Email').fill(email)
  await page.getByLabel('Password', { exact: true }).fill(password)
  await page.getByRole('group', { name: 'Accedi' }).getByRole('button', { name: 'Accedi' }).click()
}

// Prenota dal sito: servizi, primo giorno libero, n-esimo orario, conferma
async function bookFromSite(page, servicePattern, slotIndex = 0) {
  await page.goto('/')
  await page.getByRole('checkbox', { name: servicePattern }).check()
  await (await firstAvailableDay(page)).click()
  const booking = page.getByRole('region', { name: 'Prenota' })
  const slot = booking.getByRole('group', { name: "L'orario" }).getByRole('button').nth(slotIndex)
  const time = await slot.textContent()
  await slot.click()
  await booking.getByRole('group', { name: 'Conferma' }).getByRole('button', { name: /Conferm/ }).click()
  return time
}

test('I miei appuntamenti: vedere, spostare, disdire', async ({ page }, testInfo) => {
  const email = uniqueEmail(testInfo, 'miei')
  await createCustomer({ email, firstName: 'Bruno', lastName: 'Verdi' })
  await login(page, email)
  await expect(page.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()
  await bookFromSite(page, /^Taglio Barber €18/, 4)
  await expect(page.getByRole('heading', { name: 'Appuntamento confermato' })).toBeVisible()

  await page.goto('/area-clienti')
  const card = page.locator('article').filter({ hasText: 'Taglio Barber' })
  await expect(card).toHaveCount(1)
  const before = await card.locator('.booking-card__when').textContent()

  // Spostare: un altro giorno libero, il primo orario
  await card.getByRole('button', { name: 'Sposta' }).click()
  await card.getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').nth(1).click()
  await card.getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await card.getByRole('button', { name: 'Conferma' }).click()
  await expect(page.getByText("L'appuntamento è stato spostato.")).toBeVisible()
  await expect(card.locator('.booking-card__when')).not.toHaveText(before)

  // Disdire: prima "No" (non cambia nulla), poi "Sì, disdici"
  await card.getByRole('button', { name: 'Disdici' }).click()
  await card.getByRole('group', { name: 'Conferma la disdetta' }).getByRole('button', { name: 'No' }).click()
  await expect(card.getByRole('button', { name: 'Disdici' })).toBeVisible()
  await card.getByRole('button', { name: 'Disdici' }).click()
  await card.getByRole('button', { name: 'Sì, disdici' }).click()
  await expect(page.locator('article').filter({ hasText: 'Taglio Barber' })).toHaveCount(0)
})

test('un orario preso da un altro cliente nel frattempo', async ({ page }, testInfo) => {
  const me = uniqueEmail(testInfo, 'primo')
  const other = uniqueEmail(testInfo, 'altro')
  await createCustomer({ email: me })
  await createCustomer({ email: other, firstName: 'Luca' })
  await login(page, me)
  await expect(page.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()

  await page.goto('/')
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  const day = await firstAvailableDay(page)
  await day.click()
  const booking = page.getByRole('region', { name: 'Prenota' })
  const slot = booking.getByRole('group', { name: "L'orario" }).getByRole('button').nth(6)
  const time = (await slot.textContent()).trim()
  await slot.click()
  // Proprio ora un altro cliente prende lo stesso orario
  const summary = await page.getByRole('button', { name: /Confermi la prenotazione/ }).textContent()
  const startsAt = await page.evaluate(({ summaryText }) => summaryText, { summaryText: summary })
  const dayLabel = await day.getAttribute('aria-label')
  const iso = await page.evaluate(({ dayLabel, time }) => {
    const months = ['Gennaio','Febbraio','Marzo','Aprile','Maggio','Giugno','Luglio','Agosto','Settembre','Ottobre','Novembre','Dicembre']
    const [d, m] = dayLabel.split(' ')
    const now = new Date(); let y = now.getFullYear(); const mi = months.indexOf(m); if (mi < now.getMonth()) y++
    const [hh, mm] = time.split(':').map(Number)
    return new Date(y, mi, Number(d), hh, mm).toISOString() // il browser è in ora italiana
  }, { dayLabel, time })
  void startsAt
  await bookAs(other, ['taglio-barber'], iso)

  await booking.getByRole('group', { name: 'Conferma' }).getByRole('button', { name: /Conferm/ }).click()
  await expect(booking.getByRole('alert')).toContainText('non è più disponibile')
  // L'orario è sparito dalla lista
  await expect(booking.getByRole('group', { name: "L'orario" }).getByRole('button', { name: time, exact: true })).toHaveCount(0)
})

test('accesso con password sbagliata, poi password dimenticata', async ({ page }, testInfo) => {
  const email = uniqueEmail(testInfo, 'password')
  await createCustomer({ email })
  await login(page, email, 'Sbagliata-999')
  await expect(page.getByRole('alert')).toBeVisible()
  await testInfo.attach('password-sbagliata', { body: await page.screenshot(), contentType: 'image/png' })

  await page.getByRole('button', { name: /dimenticat/i }).click()
  await page.getByLabel('Email').fill(email)
  await page.getByRole('button', { name: /invia|link/i }).click()
  const message = await waitForEmail(email, 'Scelga una nuova password')
  await page.goto(linkIn(message))
  const nuova = 'Nuova-5678'
  await page.getByLabel(/password/i).first().fill(nuova)
  await page.getByRole('button', { name: /salva|conferma|nuova password/i }).click()
  // Password salvata: torna al sito con l'accesso fatto
  await expect(page.getByRole('link', { name: 'Il mio account' })).toBeVisible()
  // Esce e rientra con la password nuova
  await page.goto('/area-clienti')
  await page.getByRole('button', { name: /Esci/ }).click()
  await login(page, email, nuova)
  await expect(page.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()
})
