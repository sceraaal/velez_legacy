// Prove di "aspetto" su ogni dispositivo:
// - una foto di ogni pagina (in test-results/foto/<dispositivo>/), da guardare a occhio,
//   con accanto il resoconto di accessibilità (<pagina>-accessibilita.json)
// - niente che esce dallo schermo in larghezza (scorrimento laterale sul telefono)
// - nessun errore nella console del browser
// - accessibilità con axe: contrasto, etichette dei campi, nomi dei pulsanti...
import fs from 'node:fs'
import path from 'node:path'
import { test, expect } from '@playwright/test'
import AxeBuilder from '@axe-core/playwright'
import { PASSWORD, createCustomer, createStaff, insertBooking, openDays, resetDatabase, uniqueEmail } from './helpers.js'

const PHOTO_DIR = path.resolve(import.meta.dirname, '../../test-results/foto')

test.beforeAll(async () => {
  await resetDatabase()
})

async function login(page, email) {
  await page.goto('/area-clienti')
  await page.getByLabel('Email').fill(email)
  await page.getByLabel('Password', { exact: true }).fill(PASSWORD)
  await page.getByRole('group', { name: 'Accedi' }).getByRole('button', { name: 'Accedi' }).click()
}

// I controlli comuni a ogni pagina
async function checkPage(page, testInfo, name) {
  // aspetta che le immagini e i caratteri siano caricati prima della foto
  await page.waitForLoadState('networkidle')
  await page.evaluate(() => document.fonts.ready)

  const file = path.join(PHOTO_DIR, testInfo.project.name, `${name}.png`)
  await page.screenshot({ path: file, fullPage: true })
  await testInfo.attach(name, { path: file, contentType: 'image/png' })

  // Niente scorrimento laterale: la pagina non è più larga dello schermo
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
  expect(overflow, `${name}: qualcosa esce dallo schermo di ${overflow}px`).toBeLessThanOrEqual(0)

  // Accessibilità: solo i problemi "gravi" o "critici" fanno fallire la prova,
  // gli altri finiscono nel resoconto (allegato "axe-<pagina>")
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']).analyze()
  const summary = results.violations.map((v) => ({
    id: v.id, impact: v.impact, help: v.help, elements: v.nodes.slice(0, 5).map((n) => n.target.join(' ')),
  }))
  const report = path.join(PHOTO_DIR, testInfo.project.name, `${name}-accessibilita.json`)
  fs.writeFileSync(report, JSON.stringify(summary, null, 2))
  await testInfo.attach(`axe-${name}`, { path: report, contentType: 'application/json' })
  const serious = summary.filter((v) => v.impact === 'serious' || v.impact === 'critical')
  expect.soft(serious, `${name}: problemi di accessibilità`).toEqual([])
}

// Raccoglie gli errori della console durante la prova
function watchConsole(page) {
  const errors = []
  page.on('console', (msg) => { if (msg.type() === 'error') errors.push(msg.text()) })
  page.on('pageerror', (err) => errors.push(err.message))
  return errors
}

test('pagine pubbliche: home, accedi, registrati', async ({ page }, testInfo) => {
  const errors = watchConsole(page)
  await page.goto('/')
  await expect(page.getByRole('heading', { name: 'Listino' })).toBeVisible()
  await checkPage(page, testInfo, '1-home')

  // La prenotazione a metà: servizio, giorno e orario scelti
  await page.getByRole('checkbox', { name: /^Taglio Barber €18/ }).check()
  const booking = page.getByRole('region', { name: 'Prenota' })
  await booking.getByRole('group', { name: 'Il giorno' }).locator('button:not([disabled])').first().click()
  await booking.getByRole('group', { name: "L'orario" }).getByRole('button').first().click()
  await checkPage(page, testInfo, '2-prenota-scelta-fatta')

  await page.goto('/area-clienti')
  await checkPage(page, testInfo, '3-accedi')
  await page.getByRole('button', { name: 'Registrati' }).first().click()
  await checkPage(page, testInfo, '4-registrati')
  expect(errors).toEqual([])
})

test('pagine del cliente: il suo account con un appuntamento', async ({ page }, testInfo) => {
  const errors = watchConsole(page)
  const email = uniqueEmail(testInfo, 'foto')
  const user = await createCustomer({ email, firstName: 'Marco', lastName: 'Esposito' })
  const [day] = openDays(1, 1)
  await insertBooking({ customerId: user.id, day, time: '10:00' })
  await login(page, email)
  await expect(page.getByRole('heading', { name: 'Il Suo account' })).toBeVisible()
  await checkPage(page, testInfo, '5-il-mio-account')
  expect(errors).toEqual([])
})

test('pagine di Nicolas: agenda, blocchi, clienti', async ({ page }, testInfo) => {
  const errors = watchConsole(page)
  const staffEmail = uniqueEmail(testInfo, 'nicolas')
  await createStaff(staffEmail)
  const customer = await createCustomer({ email: uniqueEmail(testInfo, 'cliente'), firstName: 'Anna', lastName: 'Ricci' })
  const [day] = openDays(1, 1)
  await insertBooking({ customerId: customer.id, day, time: '09:30' })

  await login(page, staffEmail)
  await expect(page).toHaveURL(/\/agenda/)
  const agenda = page.getByRole('region', { name: 'Agenda' })
  await agenda.getByRole('button', { name: 'Giorno dopo' }).click()
  await checkPage(page, testInfo, '6-agenda')
  await agenda.getByRole('button', { name: '+ Nuovo appuntamento' }).click()
  await checkPage(page, testInfo, '7-nuovo-appuntamento')
  await agenda.getByRole('button', { name: 'Blocchi' }).click()
  await checkPage(page, testInfo, '8-blocchi')
  await agenda.getByRole('button', { name: 'Clienti' }).click()
  await checkPage(page, testInfo, '9-clienti')
  expect(errors).toEqual([])
})
