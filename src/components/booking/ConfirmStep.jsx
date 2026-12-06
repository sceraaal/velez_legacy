import { useEffect, useState } from 'react'
import { fetchMyProfile } from '../../lib/auth.js'
import { amIBlocked } from '../../lib/bookingApi.js'
import { contacts } from '../../lib/contacts.js'

// L'ultimo passo della prenotazione, dopo servizi, giorno e orario.
// - Chi non ha fatto l'accesso vede "Per prenotare acceda o si registri"
//   con i due bottoni: onLogin('login') o onLogin('register').
// - Chi è dentro vede "Prenota come Anna Rossi" e il bottone Conferma.
// - Chi è bloccato (2 appuntamenti saltati, migrazione 16) vede invece
//   l'invito a contattare il salone, con telefono e WhatsApp.
// Resta sempre "montato" e viene solo nascosto finché non c'è un orario
// (vedi BookingSection), come faceva il vecchio modulo dei dati.

function ConfirmStep({ hidden, session, authLoading, sending, onLogin, onConfirm }) {
  return (
    <div className="confirm-step" id="prenota-conferma" hidden={hidden}>
      <fieldset className="booking-step" disabled={sending}>
        <legend className="booking-step__title">Conferma</legend>
        {authLoading && <p className="booking__message">Caricamento…</p>}
        {!authLoading && !session && <LoginPrompt onLogin={onLogin} />}
        {!authLoading && session && (
          // key: se cambia l'utente, il componente riparte da zero
          <SignedInConfirm key={session.user.id} userId={session.user.id} sending={sending} onConfirm={onConfirm} />
        )}
      </fieldset>
    </div>
  )
}

function LoginPrompt({ onLogin }) {
  return (
    <>
      <p className="confirm-step__text">
        Per prenotare acceda al Suo account o si registri.
        <br />
        Le Sue scelte restano salvate.
      </p>
      <div className="confirm-step__buttons">
        <button type="button" className="customer-form__submit" onClick={() => onLogin('login')}>
          Accedi
        </button>
        <button type="button" className="confirm-step__secondary" onClick={() => onLogin('register')}>
          Registrati
        </button>
      </div>
    </>
  )
}

function SignedInConfirm({ userId, sending, onConfirm }) {
  // undefined = sto leggendo, null = nessun profilo cliente, oggetto = profilo
  const [profile, setProfile] = useState(undefined)
  // true = il cliente non può prenotare online (vedi amIBlocked)
  const [blocked, setBlocked] = useState(false)

  useEffect(() => {
    let ignore = false
    // Le due domande partono insieme; aspettiamo le risposte di entrambe
    Promise.all([fetchMyProfile(userId), amIBlocked()])
      .then(([found, isBlocked]) => {
        if (ignore) return
        setProfile(found)
        setBlocked(isBlocked)
      })
      .catch(() => {
        if (!ignore) setProfile(null)
      })
    return () => {
      ignore = true
    }
  }, [userId])

  if (profile === undefined) return <p className="booking__message">Caricamento…</p>

  // Per esempio l'account di Nicolas, creato dal pannello senza dati cliente
  if (profile === null) {
    return (
      <p className="confirm-step__text">
        Questo account non può prenotare. Acceda con un account cliente.
      </p>
    )
  }

  // Niente parola "bloccato": un invito cortese a chiamare. Gli appuntamenti
  // già presi restano validi e si gestiscono da "I miei appuntamenti".
  if (blocked) {
    return (
      <>
        <p className="confirm-step__text">
          Al momento non è possibile prenotare online.
          <br />
          Per un appuntamento contatti il salone.
        </p>
        <div className="confirm-step__buttons">
          <a className="customer-form__submit" href={`tel:${contacts.phoneLink}`}>
            Chiama {contacts.phoneDisplay}
          </a>
          <a className="confirm-step__secondary" href={contacts.whatsapp} target="_blank" rel="noreferrer">
            WhatsApp
          </a>
        </div>
      </>
    )
  }

  return (
    <>
      <p className="confirm-step__text">
        Prenota come{' '}
        <strong className="confirm-step__name">
          {profile.firstName} {profile.lastName}
        </strong>
      </p>
      <button type="button" className="customer-form__submit" onClick={onConfirm}>
        {sending ? 'Invio in corso…' : 'Conferma la prenotazione'}
      </button>
      <p className="customer-form__note">Il pagamento si effettua in salone.</p>
    </>
  )
}

export default ConfirmStep
