-- SOLO COPIA LOCALE (npx supabase start / db reset), per le prove automatiche.
-- NON lanciarlo sul progetto online: lì i segreti veri ci sono già.
--
-- Mette nel Vault i due segreti che il database usa per chiamare la Edge
-- Function delle email (booking-email), con valori finti:
--   - l'indirizzo della funzione dentro la copia locale (kong = la "porta" di Supabase)
--   - la stessa parola segreta finta di tests/e2e/funzioni.env
-- Se un segreto con quel nome esiste già non lo tocca.
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'booking_email_url') then
    perform vault.create_secret('http://kong:8000/functions/v1/booking-email', 'booking_email_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'booking_email_secret') then
    perform vault.create_secret('segreto-locale', 'booking_email_secret');
  end if;
end;
$$;
