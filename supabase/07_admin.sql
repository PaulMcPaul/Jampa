-- =====================================================================
--  JAMPA - Pannello amministratore completo (21 dicembre 2026)
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  Si può rilanciare senza problemi. Va lanciato DOPO 01_schema.sql.
--  Ogni funzione controlla che chi la usa sia davvero amministratore.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Elenchi per il pannello (con dati che l'app normale non vede)
-- ---------------------------------------------------------------------
create or replace function public.admin_negozi(p_cerca text default null)
returns table (id uuid, nome text, comune text, telefono text, sospeso boolean, crediti integer,
               proprietario_id uuid, proprietario text, email_proprietario text,
               prodotti integer, promozioni integer, creato_il timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  return query
    select n.id, n.nome, n.comune, n.telefono, n.sospeso, n.crediti, n.proprietario_id, pr.nome, pr.email,
           (select count(*)::integer from public.prodotti x where x.negozio_id = n.id),
           (select count(*)::integer from public.promozioni x where x.negozio_id = n.id),
           n.creato_il
      from public.negozi n
      left join public.profili pr on pr.id = n.proprietario_id
     where p_cerca is null or p_cerca = ''
        or n.nome ilike '%' || p_cerca || '%' or n.comune ilike '%' || p_cerca || '%'
        or pr.email ilike '%' || p_cerca || '%' or pr.nome ilike '%' || p_cerca || '%'
     order by n.nome;
end $$;

create or replace function public.admin_account(p_cerca text default null, p_ruolo public.ruolo default null)
returns table (id uuid, nome text, email text, ruolo public.ruolo, sospeso boolean, punti integer,
               negozi integer, notifiche integer, creato_il timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  return query
    select p.id, p.nome, p.email, p.ruolo, p.sospeso,
           (select coalesce(sum(m.punti), 0)::integer from public.movimenti_punti m where m.utente_id = p.id),
           (select count(*)::integer from public.negozi n where n.proprietario_id = p.id),
           (select count(*)::integer from public.notifiche nt where nt.utente_id = p.id),
           p.creato_il
      from public.profili p
     where (p_ruolo is null or p.ruolo = p_ruolo)
       and (p_cerca is null or p_cerca = '' or p.nome ilike '%' || p_cerca || '%' or p.email ilike '%' || p_cerca || '%')
     order by p.creato_il desc
     limit 500;
end $$;

-- ---------------------------------------------------------------------
-- 2. Crediti e punti: l'amministratore scrive QUANTI ne deve avere.
--    La differenza resta nello storico come "correzione", con la nota.
-- ---------------------------------------------------------------------
create or replace function public.admin_imposta_crediti(p_negozio uuid, p_crediti integer, p_nota text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare prima integer;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_crediti is null or p_crediti < 0 then raise exception 'I crediti non possono essere negativi'; end if;
  select crediti into prima from public.negozi where id = p_negozio for update;
  if prima is null then raise exception 'Negozio non trovato'; end if;
  if prima <> p_crediti then
    update public.negozi set crediti = p_crediti where id = p_negozio;
    insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
    values (p_negozio, 'correzione', p_crediti - prima,
            coalesce(nullif(trim(p_nota), ''), 'Correzione amministratore'));
  end if;
  return p_crediti;
end $$;

create or replace function public.admin_imposta_punti(p_utente uuid, p_punti integer, p_nota text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare prima integer;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_punti is null or p_punti < 0 then raise exception 'I punti non possono essere negativi'; end if;
  if not exists (select 1 from public.profili where id = p_utente) then raise exception 'Account non trovato'; end if;
  perform pg_advisory_xact_lock(hashtext('punti:' || p_utente::text));
  select coalesce(sum(punti), 0) into prima from public.movimenti_punti where utente_id = p_utente;
  if prima <> p_punti then
    insert into public.movimenti_punti (utente_id, punti, motivo)
    values (p_utente, p_punti - prima, coalesce(nullif(trim(p_nota), ''), 'correzione'));
  end if;
  return p_punti;
end $$;

-- ---------------------------------------------------------------------
-- 3. Eliminare un account (con negozi, prodotti, promozioni e punti).
--    Le foto nello spazio "foto" le cancella l'app prima di chiamarla.
-- ---------------------------------------------------------------------
create or replace function public.admin_elimina_account(p_profilo uuid)
returns void language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_profilo = auth.uid() then raise exception 'Non puoi eliminare il tuo account da qui'; end if;
  delete from auth.users where id = p_profilo;        -- a cascata: profilo, negozi, ecc.
  if not found then delete from public.profili where id = p_profilo; end if;
end $$;

-- Tutte le foto di un account (per cancellarle dallo spazio foto)
create or replace function public.admin_foto_account(p_profilo uuid)
returns setof text language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  return query
    select percorso from public.foto_profili where profilo_id = p_profilo
    union select f.percorso from public.foto_negozi f join public.negozi n on n.id = f.negozio_id where n.proprietario_id = p_profilo
    union select f.percorso from public.foto_prodotti f join public.prodotti p on p.id = f.prodotto_id
                 join public.negozi n on n.id = p.negozio_id where n.proprietario_id = p_profilo
    union select pr.foto from public.promozioni pr join public.negozi n on n.id = pr.negozio_id
                 where n.proprietario_id = p_profilo and pr.foto is not null;
end $$;

-- ---------------------------------------------------------------------
-- 4. Spazio foto: l'amministratore può togliere le foto di chiunque
-- ---------------------------------------------------------------------
drop policy if exists foto_elimina_admin on storage.objects;
create policy foto_elimina_admin on storage.objects for delete to authenticated
  using (bucket_id = 'foto' and public.is_admin());

-- ---------------------------------------------------------------------
-- 5. Permessi
-- ---------------------------------------------------------------------
revoke execute on function public.admin_negozi(text), public.admin_account(text, public.ruolo),
  public.admin_imposta_crediti(uuid, integer, text), public.admin_imposta_punti(uuid, integer, text),
  public.admin_elimina_account(uuid), public.admin_foto_account(uuid) from public, anon;
grant execute on function public.admin_negozi(text), public.admin_account(text, public.ruolo),
  public.admin_imposta_crediti(uuid, integer, text), public.admin_imposta_punti(uuid, integer, text),
  public.admin_elimina_account(uuid), public.admin_foto_account(uuid) to authenticated;
