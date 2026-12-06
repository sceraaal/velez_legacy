-- Dati iniziali del listino
-- Il listino completo com'era nel database il 2026-12-06: 6 sezioni e 20
-- servizi (i 14 iniziali del 2026-11-03 più i 6 del nuovo listino e i 2
-- servizi tecnici del 2026-11-09, ex migrazioni 9 e 10).
-- Come si usa: SOLO su un database nuovo, dopo il file base
-- (supabase/migrations/20261206130000_base.sql): copia questo file
-- nell'SQL Editor e premi Run.
-- Per cambiare un prezzo in seguito NON serve rilanciarlo: si usa il Table
-- Editor. I prezzi aggiornati stanno nel database, non qui.

insert into public.service_categories (id, name, position) values
  ('luxury', 'Esperienze Luxury', 1),
  ('taglio', 'Taglio', 2),
  ('barba', 'Barba e rasatura', 3),
  ('skincare', 'Skincare & trattamenti viso', 4),
  ('tecnici', 'Servizi tecnici', 5),
  ('extra', 'Extra', 6);

-- La durata del Presidential sul listino è "75-80 minuti": al calendario
-- serve un numero solo, quindi 80. Colpi di sole ("60-90 minuti") e
-- Decolorazione ("più di 2 ore"): la durata più lunga, 90 e 150.
-- from_price = true: il prezzo è "da €X" (servizi tecnici).
insert into public.services
  (id, category_id, name, price, from_price, duration_minutes, position, description) values
  -- Esperienze Luxury
  ('presidential-luxury', 'luxury', 'Presidential Luxury Experience', 55, false, 80, 1,
   'Taglio capelli sartoriale, rasatura o cura barba completa, uniti al trattamento viso high-tech completo con vapore, pulizia profonda a ultrasuoni, spazzola sonica, maschera detox, patch occhi e massaggio con sieri.'),
  ('luxury-cut', 'luxury', 'Luxury Cut Experience', 25, false, 50, 2, null),
  ('luxury-total', 'luxury', 'Luxury Total Experience', 40, false, 80, 3, null),
  ('luxury-beard', 'luxury', 'Luxury Beard Experience', 18, false, 30, 4, null),
  -- Taglio
  ('taglio-barber', 'taglio', 'Taglio Barber', 18, false, 30, 1, null),
  ('taglio-under-14', 'taglio', 'Taglio Barber Under 14', 15, false, 30, 2, null),
  ('taglio-ritual', 'taglio', 'Taglio + Ritual', 20, false, 40, 3, null),
  ('taglio-barba', 'taglio', 'Taglio Barber + Barba', 23, false, 45, 4, null),
  ('taglio-rituals-barba', 'taglio', 'Taglio Barber + Rituals + Barba', 25, false, 45, 5, null),
  -- Barba e rasatura
  ('barba-city-man', 'barba', 'Barba City Man', 10, false, 15, 1, null),
  ('rasatura-uniformata', 'barba', 'Rasatura Uniformata', 15, false, 30, 2, null),
  ('rasatura-tradizionale', 'barba', 'Rasatura Tradizionale completa', 20, false, 30, 3, null),
  ('rasatura-presidential', 'barba', 'Rasatura Presidential', 30, false, 45, 4,
   'Rasatura tradizionale completa con panni caldi e vapore, rifinitura di precisione e aggiunta di maschera viso purificante express o trattamento lenitivo post-rasatura con dispositivi tecnologici.'),
  -- Skincare & trattamenti viso
  ('deep-tech-facial', 'skincare', 'Deep Tech Facial', 25, false, 30, 1,
   'Trattamento purificante intensivo con vapore, pulizia profonda a ultrasuoni, spazzola sonica e maschera viso idratante/detox.'),
  ('royal-anti-fatigue', 'skincare', 'Royal Anti-Fatigue Treatment', 35, false, 40, 2,
   'Trattamento viso rivitalizzante anti-fatica con panni caldi, vapore, patch occhi specifici per borse e occhiaie, maschera in argilla e applicazione di siero protettivo.'),
  -- Servizi tecnici
  ('colorazione', 'tecnici', 'Colorazione Uomo', 20, true, 30, 1, null),
  ('tonalizzante', 'tecnici', 'Tonalizzante', 30, true, 30, 2, null),
  ('colpi-di-sole', 'tecnici', 'Colpi di sole', 40, true, 90, 3, null),
  ('decolorazione-totale', 'tecnici', 'Decolorazione totale', 60, true, 150, 4, null),
  -- Extra
  ('patch-occhi', 'extra', 'Patch Occhi', 3, false, 10, 1, null),
  ('maschera-detox', 'extra', 'Maschera Viso Detox (Carbone/Argilla)', 10, false, 10, 2, null),
  ('vapore-panni-caldi', 'extra', 'Trattamento Vapore & Panni Caldi Extra', 7, false, 10, 3, null);
