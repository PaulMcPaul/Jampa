-- =====================================================================
--  JAMPA - Le foto eliminate spariscono davvero dallo spazio foto
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
--  Non cancella nulla: vale per le foto eliminate da qui in avanti.
-- =====================================================================

-- Per eliminare un file, Supabase chiede anche il permesso di vederlo
-- nell'elenco. Ognuno vede solo i file della propria cartella.
drop policy if exists foto_vedi on storage.objects;
create policy foto_vedi on storage.objects for select to authenticated
  using (bucket_id = 'foto' and (storage.foldername(name))[1] = auth.uid()::text);

-- Controllo: deve comparire una riga con "tutto a posto".
select case when exists (select 1 from pg_policies
                          where schemaname = 'storage' and policyname = 'foto_vedi')
            then 'tutto a posto' else 'manca qualcosa' end as elimina_foto;
