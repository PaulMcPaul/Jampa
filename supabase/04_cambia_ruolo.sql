-- Cambia il ruolo di un account creato dal pannello di Supabase (Authentication > Users > Add user).
-- Cambia email e ruolo ('negoziante', 'utente' o 'admin') e premi "Run".
-- Le preferenze si sistemano da sole.
update public.profili set ruolo = 'negoziante' where email = 'EMAIL-DEL-NEGOZIANTE@esempio.it';
