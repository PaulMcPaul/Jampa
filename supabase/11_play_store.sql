-- =====================================================================
--  JAMPA - Regole di Google Play: posizione con l'app chiusa,
--          termini d'uso accettati, segnalazioni e negozi bloccati
--  Da incollare nell'editor SQL di Supabase e premere "Run", DOPO il 10.
--  (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Posizione con l'app chiusa. Android sveglia l'app per pochi secondi:
--    in quel momento non c'è l'accesso all'account, quindi il telefono usa
--    una sua chiave, che serve SOLO a mandare la posizione. Nel database
--    resta solo l'impronta della chiave; una chiave per account.
-- ---------------------------------------------------------------------
create table if not exists public.chiavi_posizione (
  utente_id uuid primary key references public.profili (id) on delete cascade,
  impronta text not null unique,
  creata_il timestamptz not null default now()
);
alter table public.chiavi_posizione enable row level security;
revoke all on public.chiavi_posizione from anon, authenticated;

create or replace function public._impronta(p_chiave text)
returns text language sql immutable set search_path = public as $$
  select encode(sha256(convert_to(p_chiave, 'UTF8')), 'hex');
$$;

-- Il telefono la chiede quando il cliente accende le promozioni vicine.
create or replace function public.nuova_chiave_posizione()
returns text language plpgsql security definer set search_path = public as $$
declare
  k text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if not exists (select 1 from public.preferenze_utente where utente_id = auth.uid() and notifiche) then
    raise exception 'Accendi prima «Ricevi notifiche»';
  end if;
  insert into public.chiavi_posizione (utente_id, impronta) values (auth.uid(), public._impronta(k))
  on conflict (utente_id) do update set impronta = excluded.impronta, creata_il = now();
  return k;
end $$;

-- All'uscita dall'account la chiave smette di funzionare.
create or replace function public.togli_chiave_posizione()
returns void language sql security definer set search_path = public as $$
  delete from public.chiavi_posizione where utente_id = auth.uid();
$$;

-- Come nel file 10, ma l'utente arriva da chi chiama (account o chiave).
create or replace function public._salva_posizione(p_utente uuid, p_lat double precision, p_lng double precision,
  p_comune text, p_provincia text, p_regione text)
returns void language plpgsql security definer set search_path = public as $$
declare
  prima public.preferenze_utente;
  fresca boolean;
  oggi date := (now() at time zone 'Europe/Rome')::date;
begin
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    raise exception 'Posizione non valida';
  end if;
  select * into prima from public.preferenze_utente where utente_id = p_utente for update;
  -- Senza consenso la posizione non si salva.
  if prima.utente_id is null or not prima.notifiche then return; end if;
  fresca := prima.lat is not null and prima.posizione_il > now() - interval '2 hours';

  -- Passaggi: negozi entro 3 km (ricerca veloce su un quadrato, poi distanza vera).
  insert into public.passaggi as pa (negozio_id, giorno, raggio_m, persone)
  select n.id, oggi, r.m, 1
    from public.negozi n
    cross join (values (500), (1000), (3000)) as r(m)
   where not n.sospeso
     and n.lat between p_lat - 0.03 and p_lat + 0.03
     and n.lng between p_lng - 0.045 and p_lng + 0.045
     and public.distanza_m(n.lat, n.lng, p_lat, p_lng) <= r.m
     and not (fresca and public.distanza_m(n.lat, n.lng, prima.lat, prima.lng) <= r.m)
  on conflict (negozio_id, giorno, raggio_m) do update set persone = pa.persone + 1;

  update public.preferenze_utente
     set lat = p_lat, lng = p_lng, comune = coalesce(p_comune, comune),
         provincia = coalesce(p_provincia, provincia), regione = coalesce(p_regione, regione),
         posizione_il = now()
   where utente_id = p_utente;

  perform public.pulizia_posizioni();
end $$;

create or replace function public.aggiorna_posizione(p_lat double precision, p_lng double precision,
  p_comune text default null, p_provincia text default null, p_regione text default null)
returns void language sql security definer set search_path = public as $$
  select public._salva_posizione(auth.uid(), p_lat, p_lng, p_comune, p_provincia, p_regione);
$$;

-- Usata dal telefono con l'app chiusa. Risponde false se la chiave non vale
-- più (account uscito o eliminato, consenso tolto): il telefono allora smette.
create or replace function public.aggiorna_posizione_telefono(p_chiave text, p_lat double precision,
  p_lng double precision, p_comune text default null, p_provincia text default null, p_regione text default null)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  u uuid;
begin
  select c.utente_id into u from public.chiavi_posizione c
    join public.preferenze_utente pu on pu.utente_id = c.utente_id and pu.notifiche
   where c.impronta = public._impronta(p_chiave);
  if u is null then return false; end if;
  perform public._salva_posizione(u, p_lat, p_lng, p_comune, p_provincia, p_regione);
  return true;
end $$;

-- Consenso tolto: oltre a posizione e telefono si cancella anche la chiave.
create or replace function public.al_cambio_consenso()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.notifiche and not coalesce(old.notifiche, false) then
    new.consenso_il := now();
  elsif not new.notifiche and coalesce(old.notifiche, false) then
    new.revoca_il := now();
    new.lat := null; new.lng := null; new.comune := null; new.provincia := null;
    new.regione := null; new.posizione_il := null; new.token_push := null;
    delete from public.chiavi_posizione where utente_id = new.utente_id;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 2. Termini d'uso: quale versione è stata accettata e quando.
-- ---------------------------------------------------------------------
alter table public.profili add column if not exists termini_versione text;
alter table public.profili add column if not exists termini_il timestamptz;

create or replace function public.nuovo_account()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  r public.ruolo;
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  si boolean := coalesce((m ->> 'promozioni')::boolean, false);
  inf text := left(nullif(m ->> 'informativa', ''), 20);
  ter text := left(nullif(m ->> 'termini', ''), 20);
begin
  r := case m ->> 'ruolo' when 'negoziante' then 'negoziante' else 'utente' end;
  insert into public.profili (id, ruolo, nome, email, informativa_versione, informativa_il,
                              termini_versione, termini_il)
  values (new.id, r, coalesce(m ->> 'nome', ''), new.email,
          inf, case when inf is not null then now() end,
          ter, case when ter is not null then now() end);
  if r = 'utente' then
    insert into public.preferenze_utente (utente_id, notifiche, consenso_il)
    values (new.id, si, case when si then now() end);
  end if;
  return new;
end $$;

create or replace function public.accetta_termini(p_versione text)
returns void language sql security definer set search_path = public as $$
  update public.profili set termini_versione = left(p_versione, 20), termini_il = now()
   where id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- 3. Segnalazioni di negozi, prodotti e promozioni (anche senza account).
--    Le legge solo l'amministratore.
-- ---------------------------------------------------------------------
create table if not exists public.segnalazioni (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid references public.negozi (id) on delete set null,
  prodotto_id uuid references public.prodotti (id) on delete set null,
  promozione_id uuid references public.promozioni (id) on delete set null,
  autore_id uuid references public.profili (id) on delete set null,
  negozio_nome text,                -- restano nello storico anche se il
  cosa text,                        -- negozio o il contenuto viene eliminato
  motivo text not null check (char_length(motivo) between 1 and 60),
  testo text check (char_length(testo) <= 500),
  email text check (char_length(email) <= 200),
  creata_il timestamptz not null default now(),
  push_inviata_il timestamptz,      -- notifica all'amministratore, una volta sola
  gestita_il timestamptz,
  esito text check (char_length(esito) <= 200)
);
-- Per chi aveva già lanciato la prima versione di questo file.
alter table public.segnalazioni
  add column if not exists negozio_nome text,
  add column if not exists cosa text,
  add column if not exists push_inviata_il timestamptz,
  add column if not exists esito text check (char_length(esito) <= 200),
  alter column negozio_id drop not null,
  drop constraint if exists segnalazioni_negozio_id_fkey,
  add constraint segnalazioni_negozio_id_fkey foreign key (negozio_id)
    references public.negozi (id) on delete set null;
drop function if exists public.segnala(uuid, text, text, text, uuid, uuid);
drop function if exists public.admin_segnalazione_gestita(uuid, boolean);
create index if not exists segnalazioni_negozio on public.segnalazioni (negozio_id, creata_il);
alter table public.segnalazioni enable row level security;
revoke all on public.segnalazioni from anon, authenticated;
grant select on public.segnalazioni to authenticated;
drop policy if exists segnalazioni_admin on public.segnalazioni;
create policy segnalazioni_admin on public.segnalazioni for select to authenticated using (public.is_admin());

-- Restituisce il numero della segnalazione: l'app lo passa a invia-push, che
-- avvisa l'amministratore.
create or replace function public.segnala(p_negozio uuid, p_motivo text, p_testo text default null,
  p_email text default null, p_prodotto uuid default null, p_promozione uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_nome text;
  v_prodotto public.prodotti;
  v_promo public.promozioni;
  v_autore uuid;
  v_id uuid;
begin
  select nome into v_nome from public.negozi where id = p_negozio;
  if not found then raise exception 'Negozio non trovato'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Scegli un motivo'; end if;
  -- Freno agli abusi: al massimo 30 segnalazioni al giorno per negozio.
  if (select count(*) from public.segnalazioni
       where negozio_id = p_negozio and creata_il > now() - interval '1 day') >= 30 then
    raise exception 'Abbiamo già ricevuto molte segnalazioni su questo negozio: le stiamo guardando';
  end if;
  -- Lo storico si tiene 24 mesi dalla chiusura.
  delete from public.segnalazioni where gestita_il < now() - interval '24 months';
  select * into v_prodotto from public.prodotti where id = p_prodotto and negozio_id = p_negozio;
  select * into v_promo from public.promozioni where id = p_promozione and negozio_id = p_negozio;
  select id into v_autore from public.profili where id = auth.uid();
  -- L'email si scrive solo per chi non ha un account: per gli altri si legge
  -- dal profilo, così sparisce se la persona elimina l'account.
  insert into public.segnalazioni (negozio_id, prodotto_id, promozione_id, autore_id, negozio_nome, cosa,
                                   motivo, testo, email)
  values (p_negozio, v_prodotto.id, v_promo.id, v_autore, v_nome,
          case when v_promo.id is not null then 'Promozione: ' || v_promo.titolo
               when v_prodotto.id is not null then 'Prodotto: ' || v_prodotto.nome end,
          left(trim(p_motivo), 60), left(nullif(trim(p_testo), ''), 500),
          case when v_autore is null then left(nullif(trim(p_email), ''), 200) end)
  returning id into v_id;
  return v_id;
end $$;

-- Con un esito la segnalazione passa nello storico; senza, torna da gestire.
create or replace function public.admin_segnalazione_gestita(p_id uuid, p_esito text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo l''amministratore'; end if;
  update public.segnalazioni
     set esito = left(nullif(trim(p_esito), ''), 200),
         gestita_il = case when nullif(trim(p_esito), '') is not null then now() end
   where id = p_id;
end $$;

-- Telefoni degli amministratori: ricevono una notifica per ogni segnalazione.
create table if not exists public.telefoni_admin (
  token text primary key check (char_length(token) <= 4096),
  utente_id uuid not null references public.profili (id) on delete cascade,
  creato_il timestamptz not null default now()
);
alter table public.telefoni_admin enable row level security;
revoke all on public.telefoni_admin from anon, authenticated;

create or replace function public.registra_telefono_admin(p_token text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo l''amministratore'; end if;
  insert into public.telefoni_admin (token, utente_id) values (p_token, auth.uid())
  on conflict (token) do update set utente_id = excluded.utente_id, creato_il = now();
end $$;

create or replace function public.togli_telefono_admin(p_token text)
returns void language sql security definer set search_path = public as $$
  delete from public.telefoni_admin where token = p_token and utente_id = auth.uid();
$$;

-- Li usa la funzione invia-push.
grant select, update on public.segnalazioni to service_role;
grant select, delete on public.telefoni_admin to service_role;

-- ---------------------------------------------------------------------
-- 4. Negozi bloccati: il cliente non riceve più le loro promozioni.
-- ---------------------------------------------------------------------
create table if not exists public.negozi_bloccati (
  utente_id uuid not null references public.profili (id) on delete cascade,
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  creato_il timestamptz not null default now(),
  primary key (utente_id, negozio_id)
);
alter table public.negozi_bloccati enable row level security;
revoke all on public.negozi_bloccati from anon, authenticated;
grant select, insert, delete on public.negozi_bloccati to authenticated;
drop policy if exists bloccati_miei on public.negozi_bloccati;
create policy bloccati_miei on public.negozi_bloccati for all to authenticated
  using (utente_id = auth.uid()) with check (utente_id = auth.uid());

create or replace function public._destinatari(n public.negozi, p_modo public.modo_target, p_km numeric,
                                               p_comune text, p_provincia text, p_regione text, p_cat smallint)
returns setof uuid language sql stable security definer set search_path = public as $$
  select pu.utente_id
  from public.preferenze_utente pu
  join public.profili pr on pr.id = pu.utente_id and pr.ruolo = 'utente' and not pr.sospeso
  where pu.notifiche
    and pu.lat is not null
    and pu.posizione_il > now() - interval '2 hours'   -- app attiva di recente
    and not exists (select 1 from public.negozi_bloccati nb
                     where nb.utente_id = pu.utente_id and nb.negozio_id = n.id)
    and (case when pu.dalle <= pu.alle
              then (now() at time zone 'Europe/Rome')::time between pu.dalle and pu.alle
              else (now() at time zone 'Europe/Rome')::time >= pu.dalle
                or (now() at time zone 'Europe/Rome')::time <= pu.alle end)
    and (pu.tutte_categorie or p_cat is null or exists (
          select 1 from public.categorie_utente cu where cu.utente_id = pu.utente_id and cu.categoria_id = p_cat))
    and case p_modo
          when 'raggio'    then public.distanza_m(n.lat, n.lng, pu.lat, pu.lng) <= p_km * 1000
          when 'comune'    then lower(pu.comune) = lower(p_comune)
          when 'provincia' then lower(pu.provincia) = lower(p_provincia)
          when 'regione'   then lower(pu.regione) = lower(p_regione)
        end;
$$;

-- ---------------------------------------------------------------------
-- 5. Sospensioni: motivo e data. Il negoziante li legge nella sua pagina.
-- ---------------------------------------------------------------------
alter table public.negozi add column if not exists motivo_sospensione text;
alter table public.negozi add column if not exists sospeso_il timestamptz;
alter table public.profili add column if not exists motivo_sospensione text;
alter table public.profili add column if not exists sospeso_il timestamptz;
grant select (motivo_sospensione, sospeso_il) on public.negozi to authenticated;

drop function if exists public.admin_sospendi(text, uuid, boolean);
create or replace function public.admin_sospendi(p_tabella text, p_id uuid, p_sospeso boolean,
  p_motivo text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_tabella = 'negozi' then
    update public.negozi
       set sospeso = p_sospeso,
           motivo_sospensione = case when p_sospeso then left(nullif(trim(p_motivo), ''), 500) end,
           sospeso_il = case when p_sospeso then now() end
     where id = p_id;
  elsif p_tabella = 'profili' then
    update public.profili
       set sospeso = p_sospeso,
           motivo_sospensione = case when p_sospeso then left(nullif(trim(p_motivo), ''), 500) end,
           sospeso_il = case when p_sospeso then now() end
     where id = p_id;
  else raise exception 'Tabella non valida'; end if;
end $$;

-- Le promozioni già ricevute da un negozio sospeso non si vedono più.
drop policy if exists ricevute on public.promozioni;
create policy ricevute on public.promozioni for select to authenticated
  using (public.ho_ricevuto(id)
         and exists (select 1 from public.negozi n where n.id = negozio_id and not n.sospeso));
-- Un negozio sospeso non si può eliminare e riaprire per aggirare la
-- sospensione (chi vuole andarsene può sempre eliminare l'account).
drop policy if exists elimina on public.negozi;
create policy elimina on public.negozi for delete to authenticated
  using (proprietario_id = auth.uid() and not sospeso);

-- ---------------------------------------------------------------------
-- 6. Permessi
-- ---------------------------------------------------------------------
revoke execute on function public._impronta(text), public.al_cambio_consenso(), public.nuovo_account(),
  public._salva_posizione(uuid, double precision, double precision, text, text, text),
  public._destinatari(public.negozi, public.modo_target, numeric, text, text, text, smallint)
  from public, anon, authenticated;
revoke execute on function public.nuova_chiave_posizione(), public.togli_chiave_posizione(),
  public.accetta_termini(text), public.admin_segnalazione_gestita(uuid, text),
  public.registra_telefono_admin(text), public.togli_telefono_admin(text),
  public.admin_sospendi(text, uuid, boolean, text),
  public.aggiorna_posizione(double precision, double precision, text, text, text) from public, anon;
grant execute on function public.nuova_chiave_posizione(), public.togli_chiave_posizione(),
  public.accetta_termini(text), public.admin_segnalazione_gestita(uuid, text),
  public.registra_telefono_admin(text), public.togli_telefono_admin(text),
  public.admin_sospendi(text, uuid, boolean, text),
  public.aggiorna_posizione(double precision, double precision, text, text, text) to authenticated;
grant execute on function
  public.aggiorna_posizione_telefono(text, double precision, double precision, text, text, text),
  public.segnala(uuid, text, text, text, uuid, uuid) to anon, authenticated;

-- Controllo: deve comparire una riga con "tutto a posto".
select case when exists (select 1 from pg_proc where proname = 'aggiorna_posizione_telefono')
             and exists (select 1 from pg_proc where proname = 'segnala')
             and exists (select 1 from information_schema.tables
                          where table_schema = 'public' and table_name = 'negozi_bloccati')
             and exists (select 1 from information_schema.tables
                          where table_schema = 'public' and table_name = 'telefoni_admin')
             and exists (select 1 from information_schema.columns
                          where table_name = 'profili' and column_name = 'termini_versione')
            then 'tutto a posto' else 'manca qualcosa' end as play_store;
