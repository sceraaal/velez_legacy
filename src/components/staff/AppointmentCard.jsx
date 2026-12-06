import { useState } from 'react'
import { formatClock } from '../../lib/availability.js'
import { markNoShow, staffCancelBooking, unmarkNoShow } from '../../lib/staffApi.js'
import { formatDuration, formatPrice } from '../../utils/format.js'

// Un appuntamento nell'agenda. Si vede l'essenziale (ora, cliente, servizi,
// prezzo); toccandolo si apre il dettaglio con telefono ed email e i tasti:
// - Disdici, per gli appuntamenti non ancora finiti (passo 5a)
// - Non presentato, per quelli già iniziati (migrazione 16), e "Annulla"
//   per togliere il segno messo per sbaglio
// now = l'ora in cui l'agenda è stata caricata (vedi AgendaDay).
// onChanged(messaggio) = qualcosa è cambiato: l'agenda si ricarica e mostra
// il messaggio.

function AppointmentCard({ appointment, now, onChanged }) {
  const [open, setOpen] = useState(false)
  // 'view', 'cancel' (domanda "vuoi davvero disdire?") oppure
  // 'noShow' (domanda "vuoi davvero segnarlo come non presentato?")
  const [mode, setMode] = useState('view')
  const [sending, setSending] = useState(false)
  const [error, setError] = useState(null)
  const { startsAt, endsAt, firstName, lastName, phone, email, noShow, customerBlocked } = appointment
  const fullName = `${firstName} ${lastName}`
  const canCancel = endsAt > now && !noShow
  const canMarkNoShow = startsAt <= now && !noShow

  // Esegue un'azione sul database; se va male mostra l'errore nella scheda.
  // Alla fine la scheda torna com'era (l'agenda intanto si ricarica).
  async function run(action) {
    setSending(true)
    setError(null)
    try {
      await action()
      setMode('view')
    } catch (failure) {
      setError(failure.message)
    }
    setSending(false)
  }

  const confirmCancel = () =>
    run(async () => {
      await staffCancelBooking(appointment.id)
      onChanged("L'appuntamento è stato disdetto: l'orario è di nuovo libero.")
    })

  const confirmNoShow = () =>
    run(async () => {
      const nowBlocked = await markNoShow(appointment.id)
      onChanged(
        nowBlocked
          ? `${fullName} è segnato come non presentato. Ha saltato 2 appuntamenti: non può più prenotare online. Puoi sbloccarlo dalla linguetta Clienti.`
          : `${fullName} è segnato come non presentato.`,
      )
    })

  const undoNoShow = () =>
    run(async () => {
      await unmarkNoShow(appointment.id)
      onChanged(`Tolto il segno "non presentato" a ${fullName}.`)
    })

  const detailsId = `appuntamento-${appointment.id}`

  return (
    <article className={`appointment${noShow ? ' appointment--no-show' : ''}`}>
      <button
        type="button"
        className="appointment__summary"
        aria-expanded={open}
        aria-controls={detailsId}
        onClick={() => setOpen(!open)}
      >
        <span className="appointment__time">
          {formatClock(startsAt)}–{formatClock(endsAt)}
        </span>
        <span className="appointment__name">
          {fullName}
          {customerBlocked && <span className="status-tag">Bloccato</span>}
        </span>
        <span className="appointment__services">{appointment.serviceNames.join(' · ')}</span>
        <span className="appointment__price">{formatPrice(appointment.totalPrice, appointment.fromPrice)}</span>
        {noShow && <span className="appointment__no-show">Non presentato</span>}
      </button>

      {open && (
        <dl className="appointment__details" id={detailsId}>
          {phone && (
            <>
              <dt>Telefono</dt>
              {/* tel: apre la chiamata sul telefono; gli spazi li togliamo */}
              <dd>
                <a href={`tel:${phone.replace(/\s/g, '')}`}>{phone}</a>
              </dd>
            </>
          )}
          {email && (
            <>
              <dt>Email</dt>
              <dd>
                <a href={`mailto:${email}`}>{email}</a>
              </dd>
            </>
          )}
          <dt>Durata dei servizi</dt>
          <dd>{formatDuration(appointment.totalMinutes)}</dd>
        </dl>
      )}

      {open && (canCancel || canMarkNoShow || noShow) && (
        <div className="appointment__actions">
          {error && (
            <p className="customer-form__error" role="alert">
              {error}
            </p>
          )}

          {mode === 'view' && (
            <div className="appointment__buttons">
              {canMarkNoShow && (
                <button type="button" className="account__secondary" onClick={() => setMode('noShow')}>
                  Non presentato
                </button>
              )}
              {canCancel && (
                <button type="button" className="account__secondary" onClick={() => setMode('cancel')}>
                  Disdici
                </button>
              )}
              {noShow && (
                <button type="button" className="account__secondary" onClick={undoNoShow} disabled={sending}>
                  {sending ? 'Un momento…' : 'Annulla'}
                </button>
              )}
            </div>
          )}

          {mode === 'cancel' && (
            <div className="booking-card__confirm" role="group" aria-label="Conferma la disdetta">
              <p className="booking-card__question">
                Disdire l'appuntamento di {fullName}? Ricordati di avvisare il cliente.
              </p>
              <div className="booking-card__actions">
                <button type="button" className="account__secondary" onClick={() => setMode('view')} disabled={sending}>
                  No
                </button>
                <button type="button" className="booking-card__danger" onClick={confirmCancel} disabled={sending}>
                  {sending ? 'Disdetta…' : 'Sì, disdici'}
                </button>
              </div>
            </div>
          )}

          {mode === 'noShow' && (
            <div className="booking-card__confirm" role="group" aria-label="Conferma: cliente non presentato">
              <p className="booking-card__question">
                {fullName} non si è presentato? Al secondo appuntamento saltato non potrà più prenotare online.
              </p>
              <div className="booking-card__actions">
                <button type="button" className="account__secondary" onClick={() => setMode('view')} disabled={sending}>
                  No
                </button>
                <button type="button" className="booking-card__danger" onClick={confirmNoShow} disabled={sending}>
                  {sending ? 'Un momento…' : 'Sì, non presentato'}
                </button>
              </div>
            </div>
          )}
        </div>
      )}
    </article>
  )
}

export default AppointmentCard
