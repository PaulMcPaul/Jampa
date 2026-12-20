-- Rende amministratore un account già registrato.
-- 1) Registrati prima dall'app (come Utente) con la tua email.
-- 2) Cambia l'email qui sotto e premi "Run".
update public.profili set ruolo = 'admin' where email = 'LA-TUA-EMAIL@esempio.it';
