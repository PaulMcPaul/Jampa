-- =====================================================================
--  JAMPA - Privacy (consensi, eliminazione account, posizione a tempo)
--          e storico anonimo dei passaggi vicino ai negozi
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Consensi: quale informativa è stata accettata e quando, quando è stato
--    dato o tolto il consenso alle promozioni vicine (serve per dimostrarlo).
-- ---------------------------------------------------------------------
alter table public.profili add column if not exists informativa_versione text;
alter table public.profili add column if not exists informativa_il timestamptz;
alter table public.preferenze_utente add column if not exists consenso_il timestamptz;
alter table public.preferenze_utente add column if not exists revoca_il timestamptz;

-- I nuovi account partono con le promozioni SPENTE: si accendono solo se
-- l'utente spunta la casella in registrazione (o più tardi dal Profilo).
alter table public.preferenze_utente alter column notifiche set default false;

create or replace function public.nuovo_account()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  r public.ruolo;
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  si boolean := coalesce((m ->> 'promozioni')::boolean, false);
begin
  r := case m ->> 'ruolo' when 'negoziante' then 'negoziante' else 'utente' end;
  insert into public.profili (id, ruolo, nome, email, informativa_versione, informativa_il)
  values (new.id, r, coalesce(m ->> 'nome', ''), new.email,
          nullif(m ->> 'informativa', ''), case when nullif(m ->> 'informativa', '') is not null then now() end);
  if r = 'utente' then
    insert into public.preferenze_utente (utente_id, notifiche, consenso_il)
    values (new.id, si, case when si then now() end);
  end if;
  return new;
end $$;

-- Chi era già registrato accetta l'informativa al primo accesso con l'app nuova.
create or replace function public.accetta_informativa(p_versione text)
returns void language sql security definer set search_path = public as $$
  update public.profili set informativa_versione = left(p_versione, 20), informativa_il = now()
   where id = auth.uid();
$$;

-- Consenso alle promozioni vicine: tolto = posizione e telefono cancellati subito.
create or replace function public.al_cambio_consenso()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.notifiche and not coalesce(old.notifiche, false) then
    new.consenso_il := now();
  elsif not new.notifiche and coalesce(old.notifiche, false) then
    new.revoca_il := now();
    new.lat := null; new.lng := null; new.comune := null; new.provincia := null;
    new.regione := null; new.posizione_il := null; new.token_push := null;
  end if;
  return new;
end $$;
drop trigger if exists cambio_consenso on public.preferenze_utente;
create trigger cambio_consenso before update of notifiche on public.preferenze_utente
  for each row execute function public.al_cambio_consenso();

-- ---------------------------------------------------------------------
-- 2. Storico dei passaggi: SOLO numeri per negozio, giorno e distanza.
--    Non si salva chi è passato né il suo percorso. Un "passaggio" conta
--    quando una persona con l'app entra nel raggio (500 m, 1 km, 3 km):
--    restare dentro non conta di nuovo; uscire e rientrare sì.
-- ---------------------------------------------------------------------
create table if not exists public.passaggi (
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  giorno date not null,
  raggio_m integer not null check (raggio_m in (500, 1000, 3000)),
  persone integer not null default 0,
  primary key (negozio_id, giorno, raggio_m)
);
alter table public.passaggi enable row level security;
-- Nessuna regola di lettura: si legge solo con passaggi_negozio().

create or replace function public.aggiorna_posizione(p_lat double precision, p_lng double precision,
  p_comune text default null, p_provincia text default null, p_regione text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  prima public.preferenze_utente;
  fresca boolean;
  oggi date := (now() at time zone 'Europe/Rome')::date;
begin
  select * into prima from public.preferenze_utente where utente_id = auth.uid() for update;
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
   where utente_id = auth.uid();

  perform public.pulizia_posizioni();
end $$;

-- Posizioni vecchie di 24 ore e passaggi più vecchi di 13 mesi si cancellano.
-- Gira a ogni aggiornamento di posizione (costa pochissimo).
create or replace function public.pulizia_posizioni()
returns void language sql security definer set search_path = public as $$
  update public.preferenze_utente
     set lat = null, lng = null, comune = null, provincia = null, regione = null, posizione_il = null
   where posizione_il < now() - interval '24 hours';
  delete from public.passaggi where giorno < (now() at time zone 'Europe/Rome')::date - 400;
$$;

-- Per il negoziante: passaggi per giorno e distanza negli ultimi p_giorni.
create or replace function public.passaggi_negozio(p_negozio uuid, p_giorni integer default 30)
returns table (giorno date, raggio_m integer, persone integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  return query
    select pa.giorno, pa.raggio_m, pa.persone from public.passaggi pa
     where pa.negozio_id = p_negozio
       and pa.giorno > (now() at time zone 'Europe/Rome')::date - least(greatest(p_giorni, 1), 400)
     order by pa.giorno desc, pa.raggio_m;
end $$;

-- ---------------------------------------------------------------------
-- 3. Eliminare il proprio account dall'app (lo chiede Google Play).
--    Prima l'app legge le foto con mie_foto() e le cancella, poi chiama
--    elimina_mio_account(). I pagamenti restano senza negozio (per le fatture).
-- ---------------------------------------------------------------------
create or replace function public.mie_foto()
returns setof text language sql stable security definer set search_path = public as $$
  select percorso from public.foto_profili where profilo_id = auth.uid()
  union select f.percorso from public.foto_negozi f join public.negozi n on n.id = f.negozio_id where n.proprietario_id = auth.uid()
  union select f.percorso from public.foto_prodotti f join public.prodotti p on p.id = f.prodotto_id
               join public.negozi n on n.id = p.negozio_id where n.proprietario_id = auth.uid()
  union select pr.foto from public.promozioni pr join public.negozi n on n.id = pr.negozio_id
               where n.proprietario_id = auth.uid() and pr.foto is not null;
$$;

create or replace function public.elimina_mio_account()
returns void language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'Non sei collegato'; end if;
  if public.is_admin() then raise exception 'L''amministratore non si elimina dall''app'; end if;
  delete from auth.users where id = auth.uid();        -- a cascata: profilo, negozi, punti, ecc.
  if not found then delete from public.profili where id = auth.uid(); end if;
end $$;

-- ---------------------------------------------------------------------
-- 4. Permessi
-- ---------------------------------------------------------------------
revoke execute on function public.al_cambio_consenso(), public.pulizia_posizioni() from public, anon, authenticated;
revoke execute on function public.accetta_informativa(text), public.passaggi_negozio(uuid, integer),
  public.mie_foto(), public.elimina_mio_account(),
  public.aggiorna_posizione(double precision, double precision, text, text, text) from public, anon;
grant execute on function public.accetta_informativa(text), public.passaggi_negozio(uuid, integer),
  public.mie_foto(), public.elimina_mio_account(),
  public.aggiorna_posizione(double precision, double precision, text, text, text) to authenticated;
revoke all on public.passaggi from anon, authenticated;

-- Controllo: deve comparire una riga con "tutto a posto".
select case when exists (select 1 from pg_proc where proname = 'elimina_mio_account')
             and exists (select 1 from pg_proc where proname = 'passaggi_negozio')
             and exists (select 1 from information_schema.columns
                          where table_name = 'profili' and column_name = 'informativa_versione')
            then 'tutto a posto' else 'manca qualcosa' end as privacy;
