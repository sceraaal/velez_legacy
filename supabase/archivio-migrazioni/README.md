# Archivio delle migrazioni (2026-11-03 → 2026-12-06)

Queste sono le 16 migrazioni con cui abbiamo costruito il database, già
lanciate sul database online. **Non si lanciano più**: tutto quello che fanno
è riunito nel file base `supabase/migrations/20261206130000_base.sql`.

Restano qui come diario dei lavori: ognuna spiega in cima **cosa** cambia e
**perché**. Quando i documenti dicono "(migrazione N)", il numero è quello qui
sotto.

| N | File | Cosa fa |
| --- | --- | --- |
| 1 | `20261103120000_listino.sql` | tabelle del listino e regole RLS |
| 2 | `20261103130000_listino_solo_lettura.sql` | listino in sola lettura anche nei permessi |
| 3 | `20261103140000_prenotazioni.sql` | prenotazioni, blocchi, orari occupati |
| 4 | `20261107120000_clienti.sql` | profili dei clienti e trigger di registrazione |
| 5 | `20261107130000_listino_per_clienti.sql` | listino visibile anche a chi ha fatto l'accesso |
| 6 | `20261108120000_prenotazioni_clienti.sql` | si prenota solo con l'account |
| 7 | `20261108130000_miei_appuntamenti.sql` | regole sugli orari in comune, disdire, spostare |
| 8 | `20261108140000_nomi_maiuscola.sql` | iniziale maiuscola per nome e cognome |
| 9 | `20261109120000_listino_nuovo.sql` | descrizioni, sezione Skincare, 6 servizi nuovi |
| 10 | `20261109130000_servizi_tecnici_nuovi.sql` | Colpi di sole e Decolorazione totale |
| 11 | `20261109140000_area_nicolas.sql` | tabella `staff` e agenda di Nicolas |
| 12 | `20261110120000_blocchi_e_disdetta_nicolas.sql` | blocchi e disdetta da Nicolas |
| 13 | `20261110130000_clienti_e_inserimento_a_mano.sql` | clienti senza account, storico, inserimento a mano |
| 14 | `20261117120000_email_prenotazioni.sql` | email di conferma, disdetta e spostamento |
| 15 | `20261117130000_promemoria_email.sql` | promemoria 24 ore e 2 ore prima |
| 16 | `20261206120000_clienti_non_presentati.sql` | clienti non presentati e blocco |

`seed-2026-11-03.sql` è il primo listino (14 servizi), sostituito da
`supabase/seed.sql`, che ora contiene il listino completo.

Sono fuori da `supabase/migrations/` apposta: così nessuno strumento le
rilancia per sbaglio.
