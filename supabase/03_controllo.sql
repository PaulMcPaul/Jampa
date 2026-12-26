-- Controllo: dice se lo schema Jampa è completo. Incolla e premi "Run".
select 'tabelle' as cosa, count(*) as trovate, 23 as attese from information_schema.tables
 where table_schema = 'public' and table_type = 'BASE TABLE'
   and table_name in ('impostazioni','categorie','pacchetti_crediti','premi','profili','negozi','prodotti',
     'foto_negozi','foto_prodotti','foto_profili','preferenze_utente','categorie_utente','movimenti_crediti',
     'promozioni','notifiche','movimenti_punti','sponsorizzati','pagamenti','passaggi',
     'chiavi_posizione','segnalazioni','negozi_bloccati','telefoni_admin')
union all
select 'funzioni', count(*), 50 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('is_admin','nuovo_account','distanza_m','imp','mio_negozio','codice_qr',
   'ho_ricevuto','mia_promozione','benvenuto_negozio','controlla_negoziante','_destinatari','anteprima_promozione',
   'invia_promozione','annulla_promozione','apri_notifica','registra_vendita_qr','aggiorna_posizione','persone_vicine',
   'compra_sponsor','carosello_home','admin_crediti','admin_punti','admin_sospendi','crediti_negozio','dopo_cambio_ruolo','admin_ruolo','accredita_pagamento',
   'accetta_informativa','al_cambio_consenso','pulizia_posizioni','passaggi_negozio','mie_foto','elimina_mio_account',
   '_impronta','nuova_chiave_posizione','togli_chiave_posizione','_salva_posizione','aggiorna_posizione_telefono',
   'accetta_termini','segnala','admin_segnalazione_gestita','registra_telefono_admin','togli_telefono_admin','negozi_vicini',
   '_puo_ricevere','_chiudi_promozione','_chiudi_scadute','_consegna_a_chi_passa','_sveglia_push','prendi_push')
union all
select 'regole di sicurezza', count(*), 46 from pg_policies where schemaname = 'public'
union all
select 'regole foto', count(*), 6 from pg_policies where schemaname = 'storage' and policyname like 'foto_%'
union all
select 'trigger', count(*), 6 from pg_trigger where tgname in ('alla_registrazione','cambio_ruolo','crediti_benvenuto','solo_negozianti','cambio_consenso','promozione_eliminata')
union all
select 'spazio foto', count(*), 1 from storage.buckets where id = 'foto'
union all
select 'categorie', count(*), 12 from public.categorie;
