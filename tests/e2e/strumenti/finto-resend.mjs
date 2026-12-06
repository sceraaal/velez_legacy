// Finto Resend per le prove automatiche: al posto di spedire le email le salva
// come file JSON in test-results/email/, così le prove possono leggerle.
// Lo avvia Playwright da solo (vedi playwright.config.js, webServer).
import http from 'node:http'
import fs from 'node:fs'
import path from 'node:path'

const DIR = path.resolve(import.meta.dirname, '../../../test-results/email')
fs.mkdirSync(DIR, { recursive: true })
let n = 0

http
  .createServer((req, res) => {
    // GET: serve a Playwright per capire che il finto Resend è acceso
    if (req.method !== 'POST') {
      res.end('finto Resend acceso')
      return
    }
    let body = ''
    req.on('data', (chunk) => (body += chunk))
    req.on('end', () => {
      n++
      fs.writeFileSync(path.join(DIR, `${Date.now()}-${n}.json`), body)
      res.writeHead(200, { 'content-type': 'application/json' })
      res.end(JSON.stringify({ id: `finto-${n}` }))
    })
  })
  .listen(4010, '0.0.0.0')
