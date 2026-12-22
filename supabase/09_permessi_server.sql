-- Permessi per le funzioni del server (crea-pagamento, stripe-webhook, invia-push).
-- Nei progetti Supabase nuovi le tabelle non li hanno più in automatico: senza,
-- le funzioni non leggono i negozi e "Compra" dice "Negozio non tuo".
-- (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
grant usage on schema public to service_role;
grant select on public.negozi, public.pacchetti_crediti, public.profili to service_role;
grant select, update on public.promozioni, public.preferenze_utente to service_role;
grant select on public.notifiche to service_role;
grant select, insert, update on public.pagamenti to service_role;
grant execute on function public.accredita_pagamento(uuid, text, boolean) to service_role;

-- Controllo: deve comparire una riga con "tutto a posto".
select case when has_table_privilege('service_role', 'public.negozi', 'select')
             and has_table_privilege('service_role', 'public.pacchetti_crediti', 'select')
             and has_table_privilege('service_role', 'public.pagamenti', 'insert')
            then 'tutto a posto' else 'manca qualcosa' end as permessi;
