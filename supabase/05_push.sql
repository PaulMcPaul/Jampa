-- Notifiche push: segna quando sono partite le push di una promozione,
-- così la funzione invia-push le manda una volta sola.
-- (È già dentro 01_schema.sql: basta lanciare uno dei due.)
alter table public.promozioni add column if not exists push_inviata_il timestamptz;
