-- =====================================================================
--  JAMPA - Schema del database (Supabase / PostgreSQL)
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  Si può rilanciare quante volte vuoi: non cancella i dati e non duplica nulla.
--  Crea tabelle, regole di sicurezza (RLS), funzioni e lo spazio foto.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Tipi
-- ---------------------------------------------------------------------
do $$ begin create type public.ruolo as enum ('negoziante', 'utente', 'admin'); exception when duplicate_object then null; end $$;
do $$ begin create type public.modo_target as enum ('raggio', 'comune', 'provincia', 'regione'); exception when duplicate_object then null; end $$;
do $$ begin create type public.stato_notifica as enum ('nuova', 'aperta', 'portami'); exception when duplicate_object then null; end $$;
do $$ begin create type public.tipo_movimento as enum ('benvenuto', 'acquisto', 'promozione', 'sponsor', 'correzione'); exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
-- 1. Impostazioni modificabili dall'amministratore
-- ---------------------------------------------------------------------
create table if not exists public.impostazioni (
  chiave text primary key,
  valore integer not null,
  descrizione text
);
insert into public.impostazioni (chiave, valore, descrizione) values
  ('crediti_benvenuto',      50, 'Crediti regalati a ogni nuovo negozio'),
  ('crediti_per_persona',     1, 'Crediti spesi per ogni persona raggiunta'),
  ('punti_acquisto_qr',      10, 'Punti all''utente quando il negoziante scansiona il QR'),
  ('punti_apertura',          1, 'Punti all''utente quando apre una notifica'),
  ('punti_apertura_max_gg',   5, 'Tetto giornaliero di punti per aperture'),
  ('sponsor_costo',          50, 'Crediti per un posto sponsorizzato'),
  ('sponsor_giorni',          7, 'Durata in giorni di un posto sponsorizzato'),
  ('sponsor_posti',           3, 'Posti sponsorizzati nel carosello')
on conflict (chiave) do nothing;

create table if not exists public.categorie (
  id smallint generated always as identity primary key,
  nome text not null unique
);
insert into public.categorie (nome) values
  ('Parrucchieri e estetica'), ('Abbigliamento'), ('Alimentari'), ('Ristoranti e bar'),
  ('Auto e moto'), ('Casa e arredo'), ('Elettronica'), ('Salute e farmacia'),
  ('Sport'), ('Ottica'), ('Fiori e regali'), ('Servizi')
on conflict (nome) do nothing;

create table if not exists public.pacchetti_crediti (
  id smallint generated always as identity primary key,
  nome text not null,
  crediti integer not null check (crediti > 0),
  prezzo_eur numeric(8,2) not null check (prezzo_eur >= 0),
  attivo boolean not null default true
);
insert into public.pacchetti_crediti (nome, crediti, prezzo_eur)
select * from (values ('Base', 100, 10), ('Plus', 500, 40), ('Pro', 1500, 99)) v
where not exists (select 1 from public.pacchetti_crediti);

create table if not exists public.premi (
  id smallint generated always as identity primary key,
  nome text not null,
  punti integer not null check (punti > 0),
  attivo boolean not null default true
);
insert into public.premi (nome, punti)
select * from (values ('Borraccia Jampa', 300), ('Maglietta Jampa', 600), ('Felpa Jampa', 1000)) v
where not exists (select 1 from public.premi);

-- ---------------------------------------------------------------------
-- 2. Profili (uno per ogni account registrato)
-- ---------------------------------------------------------------------
create table if not exists public.profili (
  id uuid primary key references auth.users (id) on delete cascade,
  ruolo public.ruolo not null default 'utente',
  nome text not null default '',
  email text,
  sospeso boolean not null default false,
  creato_il timestamptz not null default now()
);

-- Funzione di comodo: l'utente collegato è amministratore?
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profili where id = auth.uid() and ruolo = 'admin' and not sospeso);
$$;

-- Alla registrazione crea il profilo. Il ruolo arriva dall'app
-- ('negoziante' o 'utente'); "admin" non si può mai scegliere da soli.
create or replace function public.nuovo_account()
returns trigger language plpgsql security definer set search_path = public as $$
declare r public.ruolo;
begin
  r := case new.raw_user_meta_data ->> 'ruolo' when 'negoziante' then 'negoziante' else 'utente' end;
  insert into public.profili (id, ruolo, nome, email)
  values (new.id, r, coalesce(new.raw_user_meta_data ->> 'nome', ''), new.email);
  if r = 'utente' then
    insert into public.preferenze_utente (utente_id) values (new.id);
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 3. Negozi, prodotti, foto
-- ---------------------------------------------------------------------
create table if not exists public.negozi (
  id uuid primary key default gen_random_uuid(),
  proprietario_id uuid not null references public.profili (id) on delete cascade,
  nome text not null check (length(nome) between 1 and 120),
  titolare text,
  email text,
  telefono text,
  categoria_id smallint references public.categorie (id),
  indirizzo text,
  comune text not null default 'Busto Arsizio',
  provincia text not null default 'VA',
  regione text not null default 'Lombardia',
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  crediti integer not null default 0 check (crediti >= 0),
  sospeso boolean not null default false,
  creato_il timestamptz not null default now()
);
create index if not exists negozi_proprietario_id_idx on public.negozi (proprietario_id);

create table if not exists public.prodotti (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  nome text not null check (length(nome) between 1 and 120),
  prezzo numeric(10,2) check (prezzo >= 0),
  descrizione text,
  creato_il timestamptz not null default now()
);
create index if not exists prodotti_negozio_id_idx on public.prodotti (negozio_id);
create index if not exists prodotti_creato_il_idx on public.prodotti (creato_il desc);

-- Foto: il file sta nello spazio "foto" di Supabase, qui solo il percorso.
-- Il percorso inizia sempre con l'id di chi carica: <id_account>/....
create table if not exists public.foto_negozi (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  percorso text not null,
  ordine smallint not null default 0
);
create table if not exists public.foto_prodotti (
  id uuid primary key default gen_random_uuid(),
  prodotto_id uuid not null references public.prodotti (id) on delete cascade,
  percorso text not null,
  ordine smallint not null default 0
);
create table if not exists public.foto_profili (
  id uuid primary key default gen_random_uuid(),
  profilo_id uuid not null references public.profili (id) on delete cascade,
  percorso text not null,
  ordine smallint not null default 0
);
create index if not exists foto_negozi_negozio_id_idx on public.foto_negozi (negozio_id);
create index if not exists foto_prodotti_prodotto_id_idx on public.foto_prodotti (prodotto_id);
create index if not exists foto_profili_profilo_id_idx on public.foto_profili (profilo_id);

-- ---------------------------------------------------------------------
-- 4. Preferenze e posizione dell'utente (privata: la vede solo lui)
-- ---------------------------------------------------------------------
create table if not exists public.preferenze_utente (
  utente_id uuid primary key references public.profili (id) on delete cascade,
  tutte_categorie boolean not null default true,
  notifiche boolean not null default true,
  dalle time not null default '00:00',
  alle  time not null default '23:59',
  lat double precision,
  lng double precision,
  comune text,
  provincia text,
  regione text,
  posizione_il timestamptz,
  token_push text           -- token Firebase per le notifiche sul telefono
);
create table if not exists public.categorie_utente (
  utente_id uuid not null references public.profili (id) on delete cascade,
  categoria_id smallint not null references public.categorie (id) on delete cascade,
  primary key (utente_id, categoria_id)
);

-- Il trigger di registrazione va creato dopo la tabella preferenze
drop trigger if exists alla_registrazione on auth.users;
create trigger alla_registrazione after insert on auth.users
  for each row execute function public.nuovo_account();

-- ---------------------------------------------------------------------
-- 5. Crediti, promozioni, notifiche ricevute, punti, sponsorizzati
-- ---------------------------------------------------------------------
create table if not exists public.movimenti_crediti (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  tipo public.tipo_movimento not null,
  crediti integer not null,              -- + entrata, - uscita
  euro numeric(8,2),
  pacchetto_id smallint references public.pacchetti_crediti (id),
  nota text,
  creato_il timestamptz not null default now()
);
create index if not exists movimenti_crediti_negozio_id_creato_il_idx on public.movimenti_crediti (negozio_id, creato_il desc);

create table if not exists public.promozioni (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  prodotto_id uuid references public.prodotti (id) on delete set null,
  categoria_id smallint references public.categorie (id),
  titolo text not null check (length(titolo) between 1 and 80),
  testo text check (length(testo) <= 500),
  sconto smallint check (sconto between 0 and 100),
  modo public.modo_target not null,
  raggio_km numeric(5,2) check (raggio_km > 0 and raggio_km <= 50),
  comune text,
  provincia text,
  regione text,
  raggiunti integer not null default 0,
  costo integer not null default 0,
  annullata boolean not null default false,
  creata_il timestamptz not null default now()
);
create index if not exists promozioni_negozio_id_creata_il_idx on public.promozioni (negozio_id, creata_il desc);
-- Quando sono partite le notifiche push (le manda la funzione invia-push, una volta sola)
alter table public.promozioni add column if not exists push_inviata_il timestamptz;

create table if not exists public.notifiche (
  id uuid primary key default gen_random_uuid(),
  promozione_id uuid not null references public.promozioni (id) on delete cascade,
  utente_id uuid not null references public.profili (id) on delete cascade,
  stato public.stato_notifica not null default 'nuova',
  codice_qr text not null unique,
  aperta_il timestamptz,
  acquisto_il timestamptz,
  creata_il timestamptz not null default now(),
  unique (promozione_id, utente_id)
);
create index if not exists notifiche_utente_id_creata_il_idx on public.notifiche (utente_id, creata_il desc);

create table if not exists public.movimenti_punti (
  id uuid primary key default gen_random_uuid(),
  utente_id uuid not null references public.profili (id) on delete cascade,
  punti integer not null,
  motivo text not null,                  -- 'apertura', 'acquisto', 'premio', 'correzione'
  notifica_id uuid references public.notifiche (id) on delete set null,
  creato_il timestamptz not null default now()
);
create index if not exists movimenti_punti_utente_id_creato_il_idx on public.movimenti_punti (utente_id, creato_il desc);

create table if not exists public.sponsorizzati (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid not null references public.negozi (id) on delete cascade,
  prodotto_id uuid references public.prodotti (id) on delete set null,
  dal timestamptz not null default now(),
  al  timestamptz not null,
  costo integer not null
);
create index if not exists sponsorizzati_al_idx on public.sponsorizzati (al);

-- ---------------------------------------------------------------------
-- 6. Funzioni di supporto
-- ---------------------------------------------------------------------
create or replace function public.distanza_m(lat1 double precision, lng1 double precision,
                                             lat2 double precision, lng2 double precision)
returns double precision language sql immutable as $$
  select 6371000 * 2 * asin(sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2) +
    cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)));
$$;

create or replace function public.imp(k text)
returns integer language sql stable security definer set search_path = public as $$
  select valore from public.impostazioni where chiave = k;
$$;

create or replace function public.mio_negozio(n uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.negozi where id = n and proprietario_id = auth.uid());
$$;

create or replace function public.codice_qr()
returns text language sql volatile as $$
  select 'J-' || string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '')
  from generate_series(1, 8);
$$;

-- Controlli usati dalle regole (evitano giri circolari tra promozioni e notifiche)
create or replace function public.ho_ricevuto(p uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.notifiche where promozione_id = p and utente_id = auth.uid());
$$;
create or replace function public.mia_promozione(p uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.promozioni pr join public.negozi n on n.id = pr.negozio_id
                 where pr.id = p and n.proprietario_id = auth.uid());
$$;

-- Regalo di benvenuto: ogni nuovo negozio riceve i crediti iniziali
create or replace function public.benvenuto_negozio()
returns trigger language plpgsql security definer set search_path = public as $$
declare c integer := public.imp('crediti_benvenuto');
begin
  update public.negozi set crediti = crediti + c where id = new.id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (new.id, 'benvenuto', c, 'Crediti di benvenuto');
  return new;
end $$;
drop trigger if exists crediti_benvenuto on public.negozi;
create trigger crediti_benvenuto after insert on public.negozi
  for each row execute function public.benvenuto_negozio();

-- Solo un account "negoziante" (o l'admin) può aprire un negozio
create or replace function public.controlla_negoziante()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and not exists (
       select 1 from public.profili where id = new.proprietario_id and ruolo = 'negoziante' and not sospeso) then
    raise exception 'Solo un account negoziante può aprire un negozio';
  end if;
  return new;
end $$;
drop trigger if exists solo_negozianti on public.negozi;
create trigger solo_negozianti before insert on public.negozi
  for each row execute function public.controlla_negoziante();

-- Chi riceverebbe una promozione (uso interno)
create or replace function public._destinatari(n public.negozi, p_modo public.modo_target, p_km numeric,
                                               p_comune text, p_provincia text, p_regione text, p_cat smallint)
returns setof uuid language sql stable security definer set search_path = public as $$
  select pu.utente_id
  from public.preferenze_utente pu
  join public.profili pr on pr.id = pu.utente_id and pr.ruolo = 'utente' and not pr.sospeso
  where pu.notifiche
    and pu.lat is not null
    and pu.posizione_il > now() - interval '2 hours'   -- app attiva di recente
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
-- 7. Azioni dell'app (le uniche vie per toccare crediti e punti)
-- ---------------------------------------------------------------------

-- Anteprima: quante persone raggiungerei (prima di spendere crediti)
create or replace function public.anteprima_promozione(p_negozio uuid, p_modo public.modo_target,
  p_raggio_km numeric default 1, p_comune text default null, p_provincia text default null,
  p_regione text default null, p_categoria smallint default null)
returns integer language plpgsql stable security definer set search_path = public as $$
declare n public.negozi;
begin
  select * into n from public.negozi where id = p_negozio;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then
    raise exception 'Negozio non tuo';
  end if;
  return (select count(*) from public._destinatari(n, p_modo, p_raggio_km, p_comune, p_provincia, p_regione, p_categoria));
end $$;

-- Invia la promozione: scala i crediti e crea una notifica (con QR) per ogni persona
create or replace function public.invia_promozione(p_negozio uuid, p_titolo text, p_testo text,
  p_sconto smallint, p_prodotto uuid, p_categoria smallint, p_modo public.modo_target,
  p_raggio_km numeric default 1, p_comune text default null, p_provincia text default null,
  p_regione text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare n public.negozi; dest uuid[]; quanti integer; costo integer; pid uuid;
begin
  select * into n from public.negozi where id = p_negozio for update;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then
    raise exception 'Negozio non tuo';
  end if;
  if n.sospeso then raise exception 'Negozio sospeso'; end if;
  if p_prodotto is not null and not exists (select 1 from public.prodotti where id = p_prodotto and negozio_id = n.id) then
    raise exception 'Prodotto non di questo negozio';
  end if;

  select coalesce(array_agg(d), '{}') into dest
    from public._destinatari(n, p_modo, p_raggio_km, p_comune, p_provincia, p_regione,
                             coalesce(p_categoria, n.categoria_id)) d;
  quanti := cardinality(dest);
  if quanti = 0 then raise exception 'Nessuna persona raggiungibile adesso'; end if;
  costo := quanti * public.imp('crediti_per_persona');
  if n.crediti < costo then
    raise exception 'Crediti insufficienti: servono %, ne hai %', costo, n.crediti;
  end if;

  insert into public.promozioni (negozio_id, prodotto_id, categoria_id, titolo, testo, sconto, modo,
                                 raggio_km, comune, provincia, regione, raggiunti, costo)
  values (n.id, p_prodotto, coalesce(p_categoria, n.categoria_id), p_titolo, p_testo, p_sconto, p_modo,
          case when p_modo = 'raggio' then p_raggio_km end, p_comune, p_provincia, p_regione, quanti, costo)
  returning id into pid;

  insert into public.notifiche (promozione_id, utente_id, codice_qr)
  select pid, u, public.codice_qr() from unnest(dest) u;

  update public.negozi set crediti = crediti - costo where id = n.id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (n.id, 'promozione', -costo, p_titolo);
  return pid;
end $$;

create or replace function public.annulla_promozione(p_promozione uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.promozioni p set annullata = true
  where p.id = p_promozione and (public.mio_negozio(p.negozio_id) or public.is_admin());
  if not found then raise exception 'Promozione non tua'; end if;
end $$;

-- L'utente apre una notifica: 1 punto, massimo 5 al giorno
create or replace function public.apri_notifica(p_notifica uuid, p_portami boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare nt public.notifiche; oggi integer;
begin
  select * into nt from public.notifiche where id = p_notifica and utente_id = auth.uid() for update;
  if nt.id is null then raise exception 'Notifica non trovata'; end if;
  if nt.stato = 'nuova' then
    update public.notifiche set stato = 'aperta', aperta_il = now() where id = nt.id;
    select coalesce(sum(punti), 0) into oggi from public.movimenti_punti
      where utente_id = auth.uid() and motivo = 'apertura'
        and (creato_il at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date;
    if oggi < public.imp('punti_apertura_max_gg') then
      insert into public.movimenti_punti (utente_id, punti, motivo, notifica_id)
      values (auth.uid(), public.imp('punti_apertura'), 'apertura', nt.id);
    end if;
  end if;
  if p_portami then
    update public.notifiche set stato = 'portami' where id = nt.id;
  end if;
end $$;

-- Il negoziante scansiona il QR del cliente in cassa: +10 punti al cliente
create or replace function public.registra_vendita_qr(p_negozio uuid, p_codice text)
returns text language plpgsql security definer set search_path = public as $$
declare nt public.notifiche; pr public.promozioni;
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  select * into nt from public.notifiche
    where codice_qr = upper(trim(replace(p_codice, 'JAMPA:', ''))) for update;
  if nt.id is null then raise exception 'Codice non valido'; end if;
  select * into pr from public.promozioni where id = nt.promozione_id;
  if pr.negozio_id <> p_negozio then raise exception 'Questo QR è di un altro negozio'; end if;
  if pr.annullata then raise exception 'Promozione annullata'; end if;
  if nt.acquisto_il is not null then raise exception 'Acquisto già registrato'; end if;
  update public.notifiche set acquisto_il = now() where id = nt.id;
  insert into public.movimenti_punti (utente_id, punti, motivo, notifica_id)
  values (nt.utente_id, public.imp('punti_acquisto_qr'), 'acquisto', nt.id);
  return pr.titolo;
end $$;

-- L'app aggiorna la posizione dell'utente (solo la sua)
create or replace function public.aggiorna_posizione(p_lat double precision, p_lng double precision,
  p_comune text default null, p_provincia text default null, p_regione text default null)
returns void language sql security definer set search_path = public as $$
  update public.preferenze_utente
     set lat = p_lat, lng = p_lng, comune = coalesce(p_comune, comune),
         provincia = coalesce(p_provincia, provincia), regione = coalesce(p_regione, regione),
         posizione_il = now()
   where utente_id = auth.uid();
$$;

-- Quante persone con l'app sono vicine al negozio adesso (solo il numero)
create or replace function public.persone_vicine(p_negozio uuid, p_km numeric default 1)
returns integer language plpgsql stable security definer set search_path = public as $$
declare n public.negozi;
begin
  select * into n from public.negozi where id = p_negozio;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  return (select count(*) from public.preferenze_utente pu
          where pu.lat is not null and pu.posizione_il > now() - interval '2 hours'
            and public.distanza_m(n.lat, n.lng, pu.lat, pu.lng) <= greatest(p_km, 0.3) * 1000);
end $$;

-- Compra un posto sponsorizzato nel carosello (50 crediti, 7 giorni, max 3 posti)
create or replace function public.compra_sponsor(p_negozio uuid, p_prodotto uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare n public.negozi; costo integer := public.imp('sponsor_costo');
begin
  perform pg_advisory_xact_lock(hashtext('sponsorizzati'));
  select * into n from public.negozi where id = p_negozio for update;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  if (select count(*) from public.sponsorizzati where al > now()) >= public.imp('sponsor_posti') then
    raise exception 'Posti sponsorizzati esauriti, riprova più avanti';
  end if;
  if p_prodotto is not null and not exists (select 1 from public.prodotti where id = p_prodotto and negozio_id = n.id) then
    raise exception 'Prodotto non di questo negozio';
  end if;
  if n.crediti < costo then raise exception 'Crediti insufficienti'; end if;
  update public.negozi set crediti = crediti - costo where id = n.id;
  insert into public.sponsorizzati (negozio_id, prodotto_id, al, costo)
  values (n.id, p_prodotto, now() + make_interval(days => public.imp('sponsor_giorni')), costo);
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (n.id, 'sponsor', -costo, 'Posto sponsorizzato');
end $$;

-- Carosello della homepage: fino a 3 sponsorizzati + ultimi prodotti, 10 in tutto
create or replace function public.carosello_home()
returns table (sponsorizzato boolean, negozio_id uuid, negozio text, prodotto_id uuid, prodotto text, prezzo numeric)
language sql stable security definer set search_path = public as $$
  (select true, n.id, n.nome, p.id, p.nome, p.prezzo
     from public.sponsorizzati s join public.negozi n on n.id = s.negozio_id and not n.sospeso
     left join public.prodotti p on p.id = s.prodotto_id
    where now() between s.dal and s.al order by s.dal limit 3)
  union all
  (select false, n.id, n.nome, p.id, p.nome, p.prezzo
     from public.prodotti p join public.negozi n on n.id = p.negozio_id and not n.sospeso
    order by p.creato_il desc limit 10)
  limit 10;
$$;

-- Solo ADMIN: correggere crediti o punti, e accreditare un acquisto di crediti.
-- (Quando ci saranno i pagamenti veri, l'accredito lo farà il sistema di pagamento.)
create or replace function public.admin_crediti(p_negozio uuid, p_crediti integer, p_nota text,
  p_pacchetto smallint default null)
returns void language plpgsql security definer set search_path = public as $$
declare pk public.pacchetti_crediti;
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_pacchetto is not null then select * into pk from public.pacchetti_crediti where id = p_pacchetto; end if;
  update public.negozi set crediti = crediti + coalesce(pk.crediti, p_crediti) where id = p_negozio;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, euro, pacchetto_id, nota)
  values (p_negozio, (case when pk.id is null then 'correzione' else 'acquisto' end)::public.tipo_movimento,
          coalesce(pk.crediti, p_crediti), pk.prezzo_eur, pk.id, p_nota);
end $$;

create or replace function public.admin_punti(p_utente uuid, p_punti integer, p_nota text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  insert into public.movimenti_punti (utente_id, punti, motivo) values (p_utente, p_punti, coalesce(p_nota, 'correzione'));
end $$;

-- Totale punti (vista comoda per l'app)
create or replace view public.saldo_punti with (security_invoker = true) as
  select utente_id, coalesce(sum(punti), 0)::integer as punti from public.movimenti_punti group by utente_id;

-- ---------------------------------------------------------------------
-- 8. Regole di sicurezza (RLS): chi può vedere e modificare cosa
-- ---------------------------------------------------------------------
alter table public.impostazioni       enable row level security;
alter table public.categorie          enable row level security;
alter table public.pacchetti_crediti  enable row level security;
alter table public.premi              enable row level security;
alter table public.profili            enable row level security;
alter table public.negozi             enable row level security;
alter table public.prodotti           enable row level security;
alter table public.foto_negozi        enable row level security;
alter table public.foto_prodotti      enable row level security;
alter table public.foto_profili       enable row level security;
alter table public.preferenze_utente  enable row level security;
alter table public.categorie_utente   enable row level security;
alter table public.movimenti_crediti  enable row level security;
alter table public.promozioni         enable row level security;
alter table public.notifiche          enable row level security;
alter table public.movimenti_punti    enable row level security;
alter table public.sponsorizzati      enable row level security;

-- L'admin può fare tutto su ogni tabella
do $$ declare t text;
begin
  foreach t in array array['impostazioni','categorie','pacchetti_crediti','premi','profili','negozi','prodotti',
    'foto_negozi','foto_prodotti','foto_profili','preferenze_utente','categorie_utente','movimenti_crediti',
    'promozioni','notifiche','movimenti_punti','sponsorizzati'] loop
    execute format('drop policy if exists admin_tutto on public.%I', t);
    execute format('create policy admin_tutto on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t);
  end loop;
end $$;

-- Elenchi pubblici (li vedono tutti, anche senza account)
drop policy if exists leggi on public.impostazioni;
create policy leggi on public.impostazioni      for select using (true);
drop policy if exists leggi on public.categorie;
create policy leggi on public.categorie         for select using (true);
drop policy if exists leggi on public.pacchetti_crediti;
create policy leggi on public.pacchetti_crediti for select using (attivo);
drop policy if exists leggi on public.premi;
create policy leggi on public.premi             for select using (attivo);

-- Profili: ognuno vede e modifica il proprio
drop policy if exists il_mio on public.profili;
create policy il_mio on public.profili for select to authenticated using (id = auth.uid());
drop policy if exists il_mio_modifica on public.profili;
create policy il_mio_modifica on public.profili for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Negozi: vetrina pubblica (non sospesi); il proprietario gestisce il suo
drop policy if exists vetrina on public.negozi;
create policy vetrina on public.negozi for select using (not sospeso or proprietario_id = auth.uid());
drop policy if exists apri on public.negozi;
create policy apri on public.negozi for insert to authenticated with check (proprietario_id = auth.uid());
drop policy if exists modifica on public.negozi;
create policy modifica on public.negozi for update to authenticated using (proprietario_id = auth.uid()) with check (proprietario_id = auth.uid());
drop policy if exists elimina on public.negozi;
create policy elimina on public.negozi for delete to authenticated using (proprietario_id = auth.uid());

-- Prodotti e foto: pubblici se il negozio è visibile; li gestisce il proprietario
drop policy if exists vetrina on public.prodotti;
create policy vetrina on public.prodotti for select
  using (exists (select 1 from public.negozi n where n.id = negozio_id and (not n.sospeso or n.proprietario_id = auth.uid())));
drop policy if exists gestisci on public.prodotti;
create policy gestisci on public.prodotti for all to authenticated
  using (public.mio_negozio(negozio_id)) with check (public.mio_negozio(negozio_id));

drop policy if exists vetrina on public.foto_negozi;
create policy vetrina on public.foto_negozi for select
  using (exists (select 1 from public.negozi n where n.id = negozio_id and (not n.sospeso or n.proprietario_id = auth.uid())));
drop policy if exists gestisci on public.foto_negozi;
create policy gestisci on public.foto_negozi for all to authenticated
  using (public.mio_negozio(negozio_id))
  with check (public.mio_negozio(negozio_id) and split_part(percorso, '/', 1) = auth.uid()::text);

drop policy if exists vetrina on public.foto_prodotti;
create policy vetrina on public.foto_prodotti for select
  using (exists (select 1 from public.prodotti p join public.negozi n on n.id = p.negozio_id
                 where p.id = prodotto_id and (not n.sospeso or n.proprietario_id = auth.uid())));
drop policy if exists gestisci on public.foto_prodotti;
create policy gestisci on public.foto_prodotti for all to authenticated
  using (exists (select 1 from public.prodotti p where p.id = prodotto_id and public.mio_negozio(p.negozio_id)))
  with check (exists (select 1 from public.prodotti p where p.id = prodotto_id and public.mio_negozio(p.negozio_id))
              and split_part(percorso, '/', 1) = auth.uid()::text);

drop policy if exists le_mie on public.foto_profili;
create policy le_mie on public.foto_profili for all to authenticated
  using (profilo_id = auth.uid())
  with check (profilo_id = auth.uid() and split_part(percorso, '/', 1) = auth.uid()::text);

-- Preferenze e posizione: solo l'utente stesso
drop policy if exists le_mie on public.preferenze_utente;
create policy le_mie on public.preferenze_utente for select to authenticated using (utente_id = auth.uid());
drop policy if exists le_mie_modifica on public.preferenze_utente;
create policy le_mie_modifica on public.preferenze_utente for update to authenticated
  using (utente_id = auth.uid()) with check (utente_id = auth.uid());
drop policy if exists le_mie on public.categorie_utente;
create policy le_mie on public.categorie_utente for all to authenticated
  using (utente_id = auth.uid()) with check (utente_id = auth.uid());

-- Crediti: il negoziante vede i movimenti del suo negozio (solo lettura)
drop policy if exists i_miei on public.movimenti_crediti;
create policy i_miei on public.movimenti_crediti for select to authenticated using (public.mio_negozio(negozio_id));

-- Promozioni: le vede il negozio che le ha inviate e chi le ha ricevute
drop policy if exists mie_inviate on public.promozioni;
create policy mie_inviate on public.promozioni for select to authenticated using (public.mio_negozio(negozio_id));
drop policy if exists ricevute on public.promozioni;
create policy ricevute on public.promozioni for select to authenticated using (public.ho_ricevuto(id));

-- Notifiche: l'utente vede le sue; il negozio vede quelle delle sue promozioni
drop policy if exists le_mie on public.notifiche;
create policy le_mie on public.notifiche for select to authenticated using (utente_id = auth.uid());
-- (il negozio non legge le notifiche: contengono i codici QR dei clienti)

-- Punti: l'utente vede i suoi (solo lettura)
drop policy if exists i_miei on public.movimenti_punti;
create policy i_miei on public.movimenti_punti for select to authenticated using (utente_id = auth.uid());

-- Sponsorizzati: pubblici in lettura
drop policy if exists leggi on public.sponsorizzati;
create policy leggi on public.sponsorizzati for select using (true);

-- Permessi di base per l'app (le regole RLS qui sopra decidono poi le singole righe)
grant usage on schema public to anon, authenticated;
grant select on all tables in schema public to anon, authenticated;
grant insert, update, delete on all tables in schema public to authenticated;
grant execute on all functions in schema public to anon, authenticated;

-- Colonne protette: nessuno (tranne le funzioni qui sopra) cambia crediti, ruolo o sospensione
revoke insert, update on public.negozi from anon, authenticated;
grant insert (proprietario_id, nome, titolare, email, telefono, categoria_id, indirizzo, comune, provincia, regione, lat, lng)
  on public.negozi to authenticated;
grant update (nome, titolare, email, telefono, categoria_id, indirizzo, comune, provincia, regione, lat, lng)
  on public.negozi to authenticated;
-- Il saldo crediti di un negozio non è pubblico: lo legge solo il proprietario con crediti_negozio()
revoke select on public.negozi from anon, authenticated;
grant select (id, proprietario_id, nome, titolare, email, telefono, categoria_id, indirizzo, comune, provincia,
              regione, lat, lng, sospeso, creato_il) on public.negozi to anon, authenticated;
revoke insert, update on public.profili from anon, authenticated;
grant update (nome) on public.profili to authenticated;
revoke insert, delete on public.preferenze_utente from anon, authenticated;
revoke update on public.preferenze_utente from anon, authenticated;
grant update (tutte_categorie, notifiche, dalle, alle, token_push) on public.preferenze_utente to authenticated;
-- (la posizione si cambia solo con aggiorna_posizione)

-- L'admin cambia crediti/ruoli/sospensioni con queste funzioni
drop function if exists public.admin_sospendi(text, uuid, boolean, text);
create or replace function public.admin_sospendi(p_tabella text, p_id uuid, p_sospeso boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_tabella = 'negozi' then update public.negozi set sospeso = p_sospeso where id = p_id;
  elsif p_tabella = 'profili' then update public.profili set sospeso = p_sospeso where id = p_id;
  else raise exception 'Tabella non valida'; end if;
end $$;

create or replace function public.crediti_negozio(p_negozio uuid)
returns integer language sql stable security definer set search_path = public as $$
  select crediti from public.negozi where id = p_negozio and (proprietario_id = auth.uid() or public.is_admin());
$$;

-- Cambio di ruolo: tiene in ordine le preferenze (solo gli utenti le hanno)
create or replace function public.dopo_cambio_ruolo()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.ruolo = 'utente' then
    insert into public.preferenze_utente (utente_id) values (new.id) on conflict do nothing;
  else
    delete from public.categorie_utente where utente_id = new.id;
    delete from public.preferenze_utente where utente_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists cambio_ruolo on public.profili;
create trigger cambio_ruolo after update of ruolo on public.profili
  for each row when (old.ruolo is distinct from new.ruolo) execute function public.dopo_cambio_ruolo();

-- Solo ADMIN: cambia il ruolo di un account (utile per chi è creato dal pannello di Supabase)
create or replace function public.admin_ruolo(p_profilo uuid, p_ruolo public.ruolo)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Solo amministratore'; end if;
  if p_profilo = auth.uid() and p_ruolo <> 'admin' then raise exception 'Non puoi togliere a te stesso il ruolo di amministratore'; end if;
  update public.profili set ruolo = p_ruolo where id = p_profilo;
end $$;

-- Sistema gli account già esistenti (per esempio creati dal pannello o cambiati a mano)
insert into public.preferenze_utente (utente_id)
  select id from public.profili where ruolo = 'utente' on conflict do nothing;
delete from public.preferenze_utente pu using public.profili p where p.id = pu.utente_id and p.ruolo <> 'utente';

-- Le funzioni interne non sono chiamabili da fuori
revoke execute on function public.nuovo_account(), public.benvenuto_negozio(), public.controlla_negoziante(),
  public.dopo_cambio_ruolo(),
  public._destinatari from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 9. Spazio foto (Storage): lettura pubblica, ognuno scrive nella sua cartella
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('foto', 'foto', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists foto_carica on storage.objects;
create policy foto_carica on storage.objects for insert to authenticated
  with check (bucket_id = 'foto' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists foto_modifica on storage.objects;
create policy foto_modifica on storage.objects for update to authenticated
  using (bucket_id = 'foto' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists foto_elimina on storage.objects;
create policy foto_elimina on storage.objects for delete to authenticated
  using (bucket_id = 'foto' and (storage.foldername(name))[1] = auth.uid()::text);

-- =====================================================================
-- 10. Miglioramenti del 21 dicembre 2026 (uguali a 06_miglioramenti.sql)
-- =====================================================================
-- ---------------------------------------------------------------------
-- 1. Carosello: ora restituisce anche la foto e, se l'app conosce la
--    posizione, mette prima i prodotti dei negozi entro 15 km.
-- ---------------------------------------------------------------------
drop function if exists public.carosello_home();
drop function if exists public.carosello_home(double precision, double precision);
create or replace function public.carosello_home(p_lat double precision default null,
                                                 p_lng double precision default null)
returns table (sponsorizzato boolean, negozio_id uuid, negozio text, prodotto_id uuid,
               prodotto text, prezzo numeric, foto text)
language sql stable security definer set search_path = public as $$
  with prima_foto_prodotto as (
    select distinct on (prodotto_id) prodotto_id, percorso
      from public.foto_prodotti order by prodotto_id, ordine, id
  ), prima_foto_negozio as (
    select distinct on (negozio_id) negozio_id, percorso
      from public.foto_negozi order by negozio_id, ordine, id
  )
  (select true, n.id, n.nome, p.id, p.nome, p.prezzo, coalesce(fp.percorso, fn.percorso)
     from public.sponsorizzati s join public.negozi n on n.id = s.negozio_id and not n.sospeso
     left join public.prodotti p on p.id = s.prodotto_id
     left join prima_foto_prodotto fp on fp.prodotto_id = p.id
     left join prima_foto_negozio fn on fn.negozio_id = n.id
    where now() between s.dal and s.al order by s.dal limit 3)
  union all
  (select false, n.id, n.nome, p.id, p.nome, p.prezzo, coalesce(fp.percorso, fn.percorso)
     from public.prodotti p join public.negozi n on n.id = p.negozio_id and not n.sospeso
     left join prima_foto_prodotto fp on fp.prodotto_id = p.id
     left join prima_foto_negozio fn on fn.negozio_id = n.id
    order by (p_lat is not null and public.distanza_m(p_lat, p_lng, n.lat, n.lng) <= 15000) desc,
             p.creato_il desc
    limit 10)
  limit 10;
$$;
grant execute on function public.carosello_home(double precision, double precision) to anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. Foto della promozione (percorso nello spazio "foto", come le altre)
-- ---------------------------------------------------------------------
alter table public.promozioni add column if not exists foto text;

-- invia_promozione con la foto: la vecchia versione (senza foto) si toglie,
-- altrimenti l'app non saprebbe quale chiamare.
drop function if exists public.invia_promozione(uuid, text, text, smallint, uuid, smallint,
  public.modo_target, numeric, text, text, text);
create or replace function public.invia_promozione(p_negozio uuid, p_titolo text, p_testo text,
  p_sconto smallint, p_prodotto uuid, p_categoria smallint, p_modo public.modo_target,
  p_raggio_km numeric default 1, p_comune text default null, p_provincia text default null,
  p_regione text default null, p_foto text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare n public.negozi; dest uuid[]; quanti integer; costo integer; pid uuid;
begin
  select * into n from public.negozi where id = p_negozio for update;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then
    raise exception 'Negozio non tuo';
  end if;
  if n.sospeso then raise exception 'Negozio sospeso'; end if;
  if p_prodotto is not null and not exists (select 1 from public.prodotti where id = p_prodotto and negozio_id = n.id) then
    raise exception 'Prodotto non di questo negozio';
  end if;
  -- La foto deve stare nella cartella di chi invia (nessuno usa foto altrui)
  if p_foto is not null and split_part(p_foto, '/', 1) <> auth.uid()::text then
    raise exception 'Foto non valida';
  end if;

  select coalesce(array_agg(d), '{}') into dest
    from public._destinatari(n, p_modo, p_raggio_km, p_comune, p_provincia, p_regione,
                             coalesce(p_categoria, n.categoria_id)) d;
  quanti := cardinality(dest);
  if quanti = 0 then raise exception 'Nessuna persona raggiungibile adesso'; end if;
  costo := quanti * public.imp('crediti_per_persona');
  if n.crediti < costo then
    raise exception 'Crediti insufficienti: servono %, ne hai %', costo, n.crediti;
  end if;

  insert into public.promozioni (negozio_id, prodotto_id, categoria_id, titolo, testo, sconto, modo,
                                 raggio_km, comune, provincia, regione, raggiunti, costo, foto)
  values (n.id, p_prodotto, coalesce(p_categoria, n.categoria_id), p_titolo, p_testo, p_sconto, p_modo,
          case when p_modo = 'raggio' then p_raggio_km end, p_comune, p_provincia, p_regione, quanti, costo,
          nullif(p_foto, ''))
  returning id into pid;

  insert into public.notifiche (promozione_id, utente_id, codice_qr)
  select pid, u, public.codice_qr() from unnest(dest) u;

  update public.negozi set crediti = crediti - costo where id = n.id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (n.id, 'promozione', -costo, p_titolo);
  return pid;
end $$;

-- ---------------------------------------------------------------------
-- 3. Storico promozioni del negoziante: solo numeri, nessun nome di cliente
-- ---------------------------------------------------------------------
drop function if exists public.storico_promozioni(uuid);
create or replace function public.storico_promozioni(p_negozio uuid)
returns table (id uuid, titolo text, testo text, sconto smallint, foto text, modo public.modo_target,
               raggio_km numeric, creata_il timestamptz, annullata boolean, costo integer,
               raggiunti integer, aperte integer, portami integer, acquisti integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  return query
    select p.id, p.titolo, p.testo, p.sconto, p.foto, p.modo, p.raggio_km, p.creata_il, p.annullata,
           p.costo, p.raggiunti,
           count(nt.aperta_il)::integer,
           count(*) filter (where nt.stato = 'portami')::integer,
           count(nt.acquisto_il)::integer
      from public.promozioni p
      left join public.notifiche nt on nt.promozione_id = p.id
     where p.negozio_id = p_negozio
     group by p.id
     order by p.creata_il desc;
end $$;

-- ---------------------------------------------------------------------
-- 4. Negozi vicini: chiunque (anche senza account) vede i negozi entro
--    il raggio scelto. La posizione arriva dal telefono e non si salva.
-- ---------------------------------------------------------------------
create or replace function public.negozi_vicini(p_lat double precision, p_lng double precision,
  p_km numeric default 2, p_categoria smallint default null)
returns table (id uuid, nome text, categoria text, indirizzo text, comune text, telefono text,
               lat double precision, lng double precision, distanza_m integer, foto text, prodotti integer)
language sql stable security definer set search_path = public as $$
  select n.id, n.nome, c.nome, n.indirizzo, n.comune, n.telefono, n.lat, n.lng,
         round(public.distanza_m(p_lat, p_lng, n.lat, n.lng))::integer,
         (select f.percorso from public.foto_negozi f where f.negozio_id = n.id order by f.ordine, f.id limit 1),
         (select count(*)::integer from public.prodotti pr where pr.negozio_id = n.id)
    from public.negozi n
    left join public.categorie c on c.id = n.categoria_id
   where not n.sospeso
     and (p_categoria is null or n.categoria_id = p_categoria)
     and public.distanza_m(p_lat, p_lng, n.lat, n.lng) <= least(greatest(p_km, 0.2), 50) * 1000
   order by 9
   limit 200;
$$;

grant execute on function public.storico_promozioni(uuid) to authenticated;
grant execute on function public.negozi_vicini(double precision, double precision, numeric, smallint) to anon, authenticated;
grant execute on function public.invia_promozione(uuid, text, text, smallint, uuid, smallint,
  public.modo_target, numeric, text, text, text, text) to authenticated;

-- =====================================================================
-- 11. Pannello amministratore (uguale a 07_admin.sql)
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

-- =====================================================================
--  JAMPA - Pagamenti dei pacchetti di crediti con Stripe
--  Da incollare nell'editor SQL di Supabase e premere "Run".
--  (È già dentro 01_schema.sql: basta lanciare uno dei due. Si può rilanciare.)
-- =====================================================================

-- Un rigo per ogni acquisto iniziato. Crediti e prezzo sono copiati qui al
-- momento dell'acquisto: se poi cambi i pacchetti, chi ha già pagato riceve
-- quello che ha comprato.
create table if not exists public.pagamenti (
  id uuid primary key default gen_random_uuid(),
  negozio_id uuid references public.negozi (id) on delete set null,
  pacchetto_id smallint references public.pacchetti_crediti (id) on delete set null,
  crediti integer not null check (crediti > 0),
  euro numeric(8,2) not null check (euro > 0),
  stato text not null default 'in_attesa' check (stato in ('in_attesa', 'pagato', 'annullato')),
  stripe_sessione text unique,
  stripe_pagamento text,
  reale boolean,                         -- false = modalità di prova di Stripe
  creato_il timestamptz not null default now(),
  pagato_il timestamptz
);
create index if not exists pagamenti_negozio_id_creato_il_idx on public.pagamenti (negozio_id, creato_il desc);

-- Il negoziante vede i suoi, l'amministratore tutti. Nessuno li scrive
-- dall'app: lo fanno solo le funzioni crea-pagamento e stripe-webhook.
alter table public.pagamenti enable row level security;
drop policy if exists i_miei on public.pagamenti;
create policy i_miei on public.pagamenti for select to authenticated
  using (public.mio_negozio(negozio_id) or public.is_admin());
revoke all on public.pagamenti from anon, authenticated;
grant select on public.pagamenti to authenticated;
grant select, insert, update on public.pagamenti to service_role;

-- Accredito: lo chiama solo stripe-webhook, quando Stripe conferma l'incasso.
-- Stripe può mandare la stessa conferma più volte: i crediti si danno una volta sola.
create or replace function public.accredita_pagamento(p_id uuid, p_stripe_pagamento text, p_reale boolean)
returns text language plpgsql security definer set search_path = public as $$
declare p public.pagamenti;
begin
  select * into p from public.pagamenti where id = p_id for update;
  if not found then return 'sconosciuto'; end if;
  if p.stato = 'pagato' then return 'gia_accreditato'; end if;

  update public.pagamenti
     set stato = 'pagato', pagato_il = now(), stripe_pagamento = p_stripe_pagamento, reale = p_reale
   where id = p.id;
  if p.negozio_id is null then return 'negozio_eliminato'; end if;

  update public.negozi set crediti = crediti + p.crediti where id = p.negozio_id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, euro, pacchetto_id, nota)
  values (p.negozio_id, 'acquisto', p.crediti, p.euro, p.pacchetto_id,
          'Acquisto di ' || p.crediti || ' crediti' || case when p_reale then '' else ' (prova)' end);
  return 'accreditato';
end $$;
revoke execute on function public.accredita_pagamento(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.accredita_pagamento(uuid, text, boolean) to service_role;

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


-- =====================================================================
-- 12. Privacy e storico dei passaggi (uguale a 10_privacy_passaggi.sql)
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

-- =====================================================================
--  JAMPA - Regole di Google Play: posizione con l'app chiusa,
--          termini d'uso accettati, segnalazioni e negozi bloccati
--  (uguale a 11_play_store.sql)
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
-- 6. Promozioni: scadenza (7 giorni se non si sceglie) e codici QR protetti.
-- ---------------------------------------------------------------------
-- Il codice QR lo vede solo il cliente che l'ha ricevuto: prima il negozio
-- poteva leggerlo e registrare vendite mai fatte.
drop policy if exists del_mio_negozio on public.notifiche;

alter table public.promozioni add column if not exists scade_il timestamptz;
update public.promozioni set scade_il = creata_il + interval '7 days' where scade_il is null;
alter table public.promozioni
  alter column scade_il set default now() + interval '7 days',
  alter column scade_il set not null;

-- Le vecchie versioni si tolgono: cambiano i dati in entrata o in uscita.
drop function if exists public.invia_promozione(uuid, text, text, smallint, uuid, smallint,
  public.modo_target, numeric, text, text, text, text);
create or replace function public.invia_promozione(p_negozio uuid, p_titolo text, p_testo text,
  p_sconto smallint, p_prodotto uuid, p_categoria smallint, p_modo public.modo_target,
  p_raggio_km numeric default 1, p_comune text default null, p_provincia text default null,
  p_regione text default null, p_foto text default null,
  p_scade_il timestamptz default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare n public.negozi; dest uuid[]; quanti integer; costo integer; pid uuid;
  scade timestamptz := coalesce(p_scade_il, now() + interval '7 days');
begin
  select * into n from public.negozi where id = p_negozio for update;
  if n.id is null or not (n.proprietario_id = auth.uid() or public.is_admin()) then
    raise exception 'Negozio non tuo';
  end if;
  if n.sospeso then raise exception 'Negozio sospeso'; end if;
  if scade <= now() or scade > now() + interval '91 days' then
    raise exception 'La scadenza deve essere tra oggi e 90 giorni';
  end if;
  if p_prodotto is not null and not exists (select 1 from public.prodotti where id = p_prodotto and negozio_id = n.id) then
    raise exception 'Prodotto non di questo negozio';
  end if;
  -- La foto deve stare nella cartella di chi invia (nessuno usa foto altrui)
  if p_foto is not null and split_part(p_foto, '/', 1) <> auth.uid()::text then
    raise exception 'Foto non valida';
  end if;

  select coalesce(array_agg(d), '{}') into dest
    from public._destinatari(n, p_modo, p_raggio_km, p_comune, p_provincia, p_regione,
                             coalesce(p_categoria, n.categoria_id)) d;
  quanti := cardinality(dest);
  if quanti = 0 then raise exception 'Nessuna persona raggiungibile adesso'; end if;
  costo := quanti * public.imp('crediti_per_persona');
  if n.crediti < costo then
    raise exception 'Crediti insufficienti: servono %, ne hai %', costo, n.crediti;
  end if;

  insert into public.promozioni (negozio_id, prodotto_id, categoria_id, titolo, testo, sconto, modo,
                                 raggio_km, comune, provincia, regione, raggiunti, costo, foto, scade_il)
  values (n.id, p_prodotto, coalesce(p_categoria, n.categoria_id), p_titolo, p_testo, p_sconto, p_modo,
          case when p_modo = 'raggio' then p_raggio_km end, p_comune, p_provincia, p_regione, quanti, costo,
          nullif(p_foto, ''), scade)
  returning id into pid;

  insert into public.notifiche (promozione_id, utente_id, codice_qr)
  select pid, u, public.codice_qr() from unnest(dest) u;

  update public.negozi set crediti = crediti - costo where id = n.id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (n.id, 'promozione', -costo, p_titolo);
  return pid;
end $$;

drop function if exists public.storico_promozioni(uuid);
create or replace function public.storico_promozioni(p_negozio uuid)
returns table (id uuid, titolo text, testo text, sconto smallint, foto text, modo public.modo_target,
               raggio_km numeric, creata_il timestamptz, annullata boolean, costo integer,
               raggiunti integer, aperte integer, portami integer, acquisti integer,
               scade_il timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  return query
    select p.id, p.titolo, p.testo, p.sconto, p.foto, p.modo, p.raggio_km, p.creata_il, p.annullata,
           p.costo, p.raggiunti,
           count(nt.aperta_il)::integer,
           count(*) filter (where nt.stato = 'portami')::integer,
           count(nt.acquisto_il)::integer,
           p.scade_il
      from public.promozioni p
      left join public.notifiche nt on nt.promozione_id = p.id
     where p.negozio_id = p_negozio
     group by p.id
     order by p.creata_il desc;
end $$;

-- Cassa: codice rifiutato se la promozione è scaduta o il negozio è sospeso.
create or replace function public.registra_vendita_qr(p_negozio uuid, p_codice text)
returns text language plpgsql security definer set search_path = public as $$
declare nt public.notifiche; pr public.promozioni;
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  if exists (select 1 from public.negozi where id = p_negozio and sospeso) then
    raise exception 'Negozio sospeso: i codici non si possono registrare';
  end if;
  select * into nt from public.notifiche
    where codice_qr = upper(trim(replace(p_codice, 'JAMPA:', ''))) for update;
  if nt.id is null then raise exception 'Codice non valido'; end if;
  select * into pr from public.promozioni where id = nt.promozione_id;
  if pr.negozio_id <> p_negozio then raise exception 'Questo QR è di un altro negozio'; end if;
  if pr.annullata then raise exception 'Promozione annullata'; end if;
  if pr.scade_il <= now() then
    raise exception 'Promozione scaduta il %', to_char(pr.scade_il at time zone 'Europe/Rome', 'DD/MM/YYYY');
  end if;
  if nt.acquisto_il is not null then raise exception 'Acquisto già registrato'; end if;
  update public.notifiche set acquisto_il = now() where id = nt.id;
  insert into public.movimenti_punti (utente_id, punti, motivo, notifica_id)
  values (nt.utente_id, public.imp('punti_acquisto_qr'), 'acquisto', nt.id);
  return pr.titolo;
end $$;

-- ---------------------------------------------------------------------
-- 7. Permessi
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
grant execute on function public.storico_promozioni(uuid), public.registra_vendita_qr(uuid, text),
  public.invia_promozione(uuid, text, text, smallint, uuid, smallint, public.modo_target, numeric, text, text,
    text, text, timestamptz) to authenticated;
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

-- =====================================================================
-- 14. Promozioni sul momento e a tempo (uguale a 12_promo_graduale.sql)
-- =====================================================================
-- ---------------------------------------------------------------------
-- 1. Colonne
-- ---------------------------------------------------------------------
-- Tutta Italia. Più sotto si confronta come testo: Postgres non lascia usare
-- un valore nuovo nello stesso lancio in cui lo si aggiunge.
alter type public.modo_target add value if not exists 'italia';

-- tetto: massimo di notifiche di una promozione a tempo. Vuoto = sul momento.
-- chiusa_il: quando l'invio graduale è finito (e i crediti avanzati sono tornati).
alter table public.promozioni add column if not exists tetto integer check (tetto between 1 and 10000);
alter table public.promozioni add column if not exists chiusa_il timestamptz;
create index if not exists promozioni_in_corso_idx on public.promozioni (scade_il)
  where tetto is not null and chiusa_il is null;

-- Vero finché la push non è partita. La funzione invia-push la prende una volta sola.
alter table public.notifiche add column if not exists push_attesa boolean not null default false;
create index if not exists notifiche_push_attesa_idx on public.notifiche (creata_il) where push_attesa;

-- ---------------------------------------------------------------------
-- 2. Chi può ricevere: le stesse regole per invio immediato e graduale
-- ---------------------------------------------------------------------
create or replace function public._puo_ricevere(pu public.preferenze_utente, n public.negozi,
  p_modo public.modo_target, p_km numeric, p_comune text, p_provincia text, p_regione text, p_cat smallint)
returns boolean language sql stable as $$
  select pu.notifiche
    and pu.lat is not null
    and pu.posizione_il > now() - interval '2 hours'   -- app attiva di recente
    and case p_modo::text
          when 'raggio'    then public.distanza_m(n.lat, n.lng, pu.lat, pu.lng) <= p_km * 1000
          when 'comune'    then lower(pu.comune) = lower(p_comune)
          when 'provincia' then lower(pu.provincia) = lower(p_provincia)
          when 'regione'   then lower(pu.regione) = lower(p_regione)
          when 'italia'    then true
        end
    and (case when pu.dalle <= pu.alle
              then (now() at time zone 'Europe/Rome')::time between pu.dalle and pu.alle
              else (now() at time zone 'Europe/Rome')::time >= pu.dalle
                or (now() at time zone 'Europe/Rome')::time <= pu.alle end)
    and (pu.tutte_categorie or p_cat is null or exists (
          select 1 from public.categorie_utente cu where cu.utente_id = pu.utente_id and cu.categoria_id = p_cat))
    and exists (select 1 from public.profili pr
                 where pr.id = pu.utente_id and pr.ruolo = 'utente' and not pr.sospeso)
    and not exists (select 1 from public.negozi_bloccati nb
                     where nb.utente_id = pu.utente_id and nb.negozio_id = n.id);
$$;

create or replace function public._destinatari(n public.negozi, p_modo public.modo_target, p_km numeric,
                                               p_comune text, p_provincia text, p_regione text, p_cat smallint)
returns setof uuid language sql stable security definer set search_path = public as $$
  select pu.utente_id from public.preferenze_utente pu
   where public._puo_ricevere(pu, n, p_modo, p_km, p_comune, p_provincia, p_regione, p_cat);
$$;

-- ---------------------------------------------------------------------
-- 3. Fine dell'invio: i crediti non usati tornano al negozio
-- ---------------------------------------------------------------------
create or replace function public._chiudi_promozione(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare p public.promozioni; usati integer; resto integer;
begin
  select * into p from public.promozioni where id = p_id for update;
  if p.id is null or p.tetto is null or p.chiusa_il is not null then return; end if;
  -- costo = crediti riservati alla partenza, in proporzione al tetto
  usati := p.raggiunti * (p.costo / p.tetto);
  resto := p.costo - usati;
  update public.promozioni set chiusa_il = now(), costo = usati where id = p.id;
  if resto > 0 then
    update public.negozi set crediti = crediti + resto where id = p.negozio_id;
    if found then
      insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
      values (p.negozio_id, 'promozione', resto, 'Crediti non usati: ' || p.titolo);
    end if;
  end if;
end $$;

-- Chiude le promozioni scadute del negozio (così il saldo che legge è giusto).
create or replace function public._chiudi_scadute(p_negozio uuid)
returns void language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  for r in select id from public.promozioni
            where negozio_id = p_negozio and tetto is not null and chiusa_il is null
              and scade_il <= now() order by id loop
    perform public._chiudi_promozione(r);
  end loop;
end $$;

-- Promozione eliminata a metà: prima si restituisce quello che avanza.
create or replace function public.prima_di_eliminare_promozione()
returns trigger language plpgsql security definer set search_path = public as $$
declare resto integer;
begin
  if old.tetto is not null and old.chiusa_il is null then
    resto := old.costo - old.raggiunti * (old.costo / old.tetto);
    if resto > 0 then
      update public.negozi set crediti = crediti + resto where id = old.negozio_id;
      if found then   -- non trovato: si sta eliminando tutto il negozio
        insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
        values (old.negozio_id, 'promozione', resto, 'Crediti non usati: ' || old.titolo);
      end if;
    end if;
  end if;
  return old;
end $$;
drop trigger if exists promozione_eliminata on public.promozioni;
create trigger promozione_eliminata before delete on public.promozioni
  for each row execute function public.prima_di_eliminare_promozione();

-- ---------------------------------------------------------------------
-- 4. Consegna a chi passa: gira a ogni posizione salvata
-- ---------------------------------------------------------------------
-- Sveglia la funzione invia-push (che manda solo le push in attesa).
create or replace function public._sveglia_push()
returns void language plpgsql security definer set search_path = public as $$
begin
  perform net.http_post(
    url := 'https://kfvcgajuvbuzcmzjwdll.supabase.co/functions/v1/invia-push',
    body := '{"in_attesa": true}'::jsonb,
    timeout_milliseconds := 30000);
exception when others then
  -- La promozione resta comunque nella lista dell'app.
  raise warning 'Push non richieste: %', sqlerrm;
end $$;

create or replace function public._consegna_a_chi_passa(p_utente uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare pu public.preferenze_utente; p public.promozioni; r record; fatte integer := 0;
begin
  select * into pu from public.preferenze_utente where utente_id = p_utente;
  for r in
    select pr.id
      from public.promozioni pr
      join public.negozi n on n.id = pr.negozio_id and not n.sospeso
      join public.profili t on t.id = n.proprietario_id and not t.sospeso
     where pr.tetto is not null and pr.chiusa_il is null and not pr.annullata
       and pr.scade_il > now()
       and not exists (select 1 from public.notifiche nt
                        where nt.promozione_id = pr.id and nt.utente_id = p_utente)
       and public._puo_ricevere(pu, n, pr.modo, pr.raggio_km, pr.comune, pr.provincia, pr.regione, pr.categoria_id)
     order by pr.id
  loop
    -- Riletta con il blocco: due persone insieme non superano il tetto.
    select * into p from public.promozioni where id = r.id for update;
    if p.id is null or p.chiusa_il is not null or p.annullata or p.raggiunti >= p.tetto then continue; end if;
    insert into public.notifiche (promozione_id, utente_id, codice_qr, push_attesa)
    values (p.id, p_utente, public.codice_qr(), true)
    on conflict (promozione_id, utente_id) do nothing;
    if not found then continue; end if;
    update public.promozioni set raggiunti = raggiunti + 1 where id = p.id;
    fatte := fatte + 1;
    if p.raggiunti + 1 >= p.tetto then perform public._chiudi_promozione(p.id); end if;
  end loop;
  if fatte > 0 then perform public._sveglia_push(); end if;
  return fatte;
end $$;

-- Come nel file 11, più la consegna delle promozioni in corso.
create or replace function public._salva_posizione(p_utente uuid, p_lat double precision, p_lng double precision,
  p_comune text, p_provincia text, p_regione text)
returns void language plpgsql security definer set search_path = public as $$
declare
  prima public.preferenze_utente;
  fresca boolean;
  scaduta uuid;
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

  -- Un problema con le promozioni non deve far perdere la posizione.
  begin
    perform public._consegna_a_chi_passa(p_utente);
    -- Ogni posizione chiude al massimo una promozione scaduta di chiunque.
    select id into scaduta from public.promozioni
     where tetto is not null and chiusa_il is null and scade_il <= now()
     order by scade_il limit 1 for update skip locked;
    if scaduta is not null then perform public._chiudi_promozione(scaduta); end if;
  exception when others then
    raise warning 'Promozioni in corso non consegnate: %', sqlerrm;
  end;
end $$;

-- ---------------------------------------------------------------------
-- 5. Invio: con p_tetto la promozione è a tempo, senza è sul momento
-- ---------------------------------------------------------------------
drop function if exists public.invia_promozione(uuid, text, text, smallint, uuid, smallint,
  public.modo_target, numeric, text, text, text, text, timestamptz);
create or replace function public.invia_promozione(p_negozio uuid, p_titolo text, p_testo text,
  p_sconto smallint, p_prodotto uuid, p_categoria smallint, p_modo public.modo_target,
  p_raggio_km numeric default 1, p_comune text default null, p_provincia text default null,
  p_regione text default null, p_foto text default null,
  p_scade_il timestamptz default null, p_tetto integer default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare n public.negozi; dest uuid[]; quanti integer; costo integer; pid uuid;
  scade timestamptz := coalesce(p_scade_il, now() + interval '7 days');
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  -- Prima di bloccare il negozio: i crediti delle promozioni scadute tornano.
  perform public._chiudi_scadute(p_negozio);
  select * into n from public.negozi where id = p_negozio for update;
  if n.id is null then raise exception 'Negozio non tuo'; end if;
  if n.sospeso then raise exception 'Negozio sospeso'; end if;
  if scade <= now() or scade > now() + interval '91 days' then
    raise exception 'La scadenza deve essere tra oggi e 90 giorni';
  end if;
  if p_tetto not between 1 and 10000 then
    raise exception 'Il numero massimo di notifiche deve essere tra 1 e 10000';
  end if;
  if p_tetto is not null and p_modo::text <> 'raggio' then
    raise exception 'Le promozioni a tempo si inviano solo entro un raggio';
  end if;
  if p_prodotto is not null and not exists (select 1 from public.prodotti where id = p_prodotto and negozio_id = n.id) then
    raise exception 'Prodotto non di questo negozio';
  end if;
  -- La foto deve stare nella cartella di chi invia (nessuno usa foto altrui)
  if p_foto is not null and split_part(p_foto, '/', 1) <> auth.uid()::text then
    raise exception 'Foto non valida';
  end if;

  select coalesce(array_agg(d), '{}') into dest from (
    select d from public._destinatari(n, p_modo, p_raggio_km, p_comune, p_provincia, p_regione,
                                      coalesce(p_categoria, n.categoria_id)) d
     limit p_tetto) x;                              -- vuoto = nessun limite
  quanti := cardinality(dest);
  if quanti = 0 and p_tetto is null then raise exception 'Nessuna persona raggiungibile adesso'; end if;
  -- Con il tetto si riservano subito tutti i crediti; quelli non usati tornano alla fine.
  costo := coalesce(p_tetto, quanti) * public.imp('crediti_per_persona');
  if n.crediti < costo then
    raise exception 'Crediti insufficienti: servono %, ne hai %', costo, n.crediti;
  end if;

  insert into public.promozioni (negozio_id, prodotto_id, categoria_id, titolo, testo, sconto, modo,
                                 raggio_km, comune, provincia, regione, raggiunti, costo, foto, scade_il, tetto)
  values (n.id, p_prodotto, coalesce(p_categoria, n.categoria_id), p_titolo, p_testo, p_sconto, p_modo,
          case when p_modo = 'raggio' then p_raggio_km end, p_comune, p_provincia, p_regione, quanti, costo,
          nullif(p_foto, ''), scade, p_tetto)
  returning id into pid;

  insert into public.notifiche (promozione_id, utente_id, codice_qr, push_attesa)
  select pid, u, public.codice_qr(), true from unnest(dest) u;

  update public.negozi set crediti = crediti - costo where id = n.id;
  insert into public.movimenti_crediti (negozio_id, tipo, crediti, nota)
  values (n.id, 'promozione', -costo, p_titolo);
  if quanti = p_tetto then perform public._chiudi_promozione(pid); end if;
  return pid;
end $$;

-- Annullata: i codici non valgono più, l'invio si ferma, i crediti non usati tornano.
create or replace function public.annulla_promozione(p_promozione uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.promozioni p set annullata = true
  where p.id = p_promozione and (public.mio_negozio(p.negozio_id) or public.is_admin());
  if not found then raise exception 'Promozione non tua'; end if;
  perform public._chiudi_promozione(p_promozione);
end $$;

-- Saldo: prima si restituiscono i crediti delle promozioni scadute.
create or replace function public.crediti_negozio(p_negozio uuid)
returns integer language plpgsql volatile security definer set search_path = public as $$
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then return null; end if;
  perform public._chiudi_scadute(p_negozio);
  return (select crediti from public.negozi where id = p_negozio);
end $$;

drop function if exists public.storico_promozioni(uuid);
create or replace function public.storico_promozioni(p_negozio uuid)
returns table (id uuid, titolo text, testo text, sconto smallint, foto text, modo public.modo_target,
               raggio_km numeric, creata_il timestamptz, annullata boolean, costo integer,
               raggiunti integer, aperte integer, portami integer, acquisti integer,
               scade_il timestamptz, tetto integer, chiusa_il timestamptz)
language plpgsql volatile security definer set search_path = public as $$
begin
  if not (public.mio_negozio(p_negozio) or public.is_admin()) then raise exception 'Negozio non tuo'; end if;
  perform public._chiudi_scadute(p_negozio);
  return query
    select p.id, p.titolo, p.testo, p.sconto, p.foto, p.modo, p.raggio_km, p.creata_il, p.annullata,
           p.costo, p.raggiunti,
           count(nt.aperta_il)::integer,
           count(*) filter (where nt.stato = 'portami')::integer,
           count(nt.acquisto_il)::integer,
           p.scade_il, p.tetto, p.chiusa_il
      from public.promozioni p
      left join public.notifiche nt on nt.promozione_id = p.id
     where p.negozio_id = p_negozio
     group by p.id
     order by p.creata_il desc;
end $$;

-- ---------------------------------------------------------------------
-- 6. Per la funzione invia-push: prende fino a 500 push in attesa, una volta
--    sola. Dopo 2 ore una promozione "vicina" non si annuncia più.
-- ---------------------------------------------------------------------
create or replace function public.prendi_push(p_promozione uuid default null)
returns jsonb language sql volatile security definer set search_path = public as $$
  with scelte as (
    select nt.id from public.notifiche nt
      join public.promozioni p on p.id = nt.promozione_id and not p.annullata and p.scade_il > now()
      join public.negozi n on n.id = p.negozio_id and not n.sospeso
     where nt.push_attesa and nt.creata_il > now() - interval '2 hours'
       and (p_promozione is null or p.id = p_promozione)
     order by nt.creata_il limit 500 for update of nt skip locked
  ), prese as (
    update public.notifiche nt set push_attesa = false from scelte s where nt.id = s.id
    returning nt.id, nt.utente_id, nt.promozione_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'notifica', x.id, 'utente', x.utente_id, 'token', pu.token_push, 'promozione', p.id,
           'titolo', p.titolo, 'testo', p.testo, 'sconto', p.sconto, 'foto', p.foto, 'negozio', n.nome)), '[]')
    from prese x
    join public.promozioni p on p.id = x.promozione_id
    join public.negozi n on n.id = p.negozio_id
    left join public.preferenze_utente pu on pu.utente_id = x.utente_id and pu.notifiche;
$$;

-- ---------------------------------------------------------------------
-- 7. Permessi
-- ---------------------------------------------------------------------
revoke execute on function public._chiudi_promozione(uuid), public._chiudi_scadute(uuid),
  public.prima_di_eliminare_promozione(), public._sveglia_push(), public._consegna_a_chi_passa(uuid),
  public._puo_ricevere(public.preferenze_utente, public.negozi, public.modo_target, numeric, text, text, text, smallint),
  public._destinatari(public.negozi, public.modo_target, numeric, text, text, text, smallint),
  public._salva_posizione(uuid, double precision, double precision, text, text, text),
  public.prendi_push(uuid) from public, anon, authenticated;
grant execute on function public.prendi_push(uuid) to service_role;
grant execute on function public.crediti_negozio(uuid), public.storico_promozioni(uuid),
  public.annulla_promozione(uuid),
  public.invia_promozione(uuid, text, text, smallint, uuid, smallint, public.modo_target, numeric, text, text,
    text, text, timestamptz, integer) to authenticated;

-- Estensione di Supabase con cui il database chiama invia-push.
do $$ begin
  create extension if not exists pg_net;
exception when others then
  raise warning 'pg_net non attiva: accendila in Database > Extensions (%)', sqlerrm;
end $$;

-- Controllo: deve comparire una riga con "tutto a posto".
select case when not exists (select 1 from pg_extension where extname = 'pg_net')
            then 'accendi pg_net in Database > Extensions'
            when exists (select 1 from pg_proc where proname = 'prendi_push')
             and (select count(*) from pg_proc where proname = 'invia_promozione') = 1
            then 'tutto a posto' else 'manca qualcosa' end as promozioni_graduali;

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
