-- Migrazione 17 – Nessuna email per gli appuntamenti già passati
--
-- Il problema (trovato nel collaudo del 2026-12-06): quando Nicolas inserisce
-- a mano un servizio GIÀ FATTO per un cliente con account, il cliente riceve
-- l'email "Nicolas ha fissato per Lei un appuntamento" con una data passata.
--
-- La correzione: la funzione del trigger delle email (send_booking_email,
-- nel file base, parte 10) non chiama la Edge Function se l'appuntamento è
-- già iniziato. Vale anche se Nicolas disdice un appuntamento vecchio.
-- Per tutto il resto non cambia nulla: conferme, disdette, spostamenti e
-- promemoria degli appuntamenti futuri partono come prima.
--
-- "create or replace" sostituisce la funzione con questa, identica a prima
-- più il controllo segnato NOVITÀ. I permessi e il trigger restano quelli di
-- prima.
--
-- Come si usa: copia TUTTO il file nell'SQL Editor di Supabase e premi Run
-- UNA volta sola, sul database online.

create or replace function public.send_booking_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event text;
  v_old_starts_at timestamptz;
  v_url text;
  v_secret text;
begin
  -- Solo i clienti con account hanno un'email. Quelli inseriti a mano senza
  -- account (walk_in_customer_id) non ricevono nulla.
  if new.customer_id is null then
    return null;
  end if;

  -- NOVITÀ (migrazione 17): nessuna email per un appuntamento già passato.
  -- Succede quando Nicolas segna a mano un servizio già fatto, o disdice un
  -- appuntamento vecchio: al cliente non serve un'email con una data passata.
  if new.starts_at < now() then
    return null;
  end if;

  -- Cosa è successo?
  if tg_op = 'INSERT' then
    if new.status <> 'confirmed' then
      return null;
    end if;
    v_event := 'created';
  elsif old.status = 'confirmed' and new.status = 'cancelled' then
    v_event := 'cancelled';
  elsif new.status = 'confirmed' and new.starts_at <> old.starts_at then
    v_event := 'moved';
    v_old_starts_at := old.starts_at;
  else
    return null;  -- nessun cambiamento che interessa al cliente
  end if;

  -- Indirizzo e parola segreta dal Vault
  select ds.decrypted_secret into v_url
  from vault.decrypted_secrets ds where ds.name = 'booking_email_url';
  select ds.decrypted_secret into v_secret
  from vault.decrypted_secrets ds where ds.name = 'booking_email_secret';

  if v_url is null or v_secret is null then
    raise warning 'Email prenotazione non inviata: mancano booking_email_url o booking_email_secret nel Vault.';
    return null;
  end if;

  perform net.http_post(
    url := v_url,
    body := jsonb_build_object(
      'booking_id', new.id,
      'event', v_event,
      'old_starts_at', v_old_starts_at,
      -- true se l'ha fatto Nicolas dall'agenda (disdetta o inserimento a mano)
      'by_staff', public.is_staff()
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_secret
    ),
    timeout_milliseconds := 10000
  );

  return null;
exception when others then
  -- Qualsiasi problema: avviso nei log (Logs → Postgres), prenotazione salva.
  raise warning 'Email prenotazione non inviata: %', sqlerrm;
  return null;
end;
$$;
