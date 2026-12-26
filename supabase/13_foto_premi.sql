-- =====================================================================
--  JAMPA - Foto dei premi
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
-- =====================================================================

-- Percorso della foto nello spazio "foto"; vuoto = premio senza foto.
-- Chi può vedere e modificare i premi non cambia: li gestisce solo l'admin.
alter table public.premi add column if not exists foto text;

-- Per eliminare un file, Supabase chiede anche il permesso di vederlo
-- nell'elenco: senza questa regola la vecchia foto resterebbe nello spazio.
drop policy if exists foto_vedi_admin on storage.objects;
create policy foto_vedi_admin on storage.objects for select to authenticated
  using (bucket_id = 'foto' and public.is_admin());

-- Fa vedere subito la nuova colonna all'app.
notify pgrst, 'reload schema';

-- Controllo: deve comparire una riga con "tutto a posto".
select case when exists (select 1 from information_schema.columns
                          where table_schema = 'public' and table_name = 'premi' and column_name = 'foto')
             and exists (select 1 from pg_policies
                          where schemaname = 'storage' and policyname = 'foto_vedi_admin')
            then 'tutto a posto' else 'manca qualcosa' end as foto_premi;
