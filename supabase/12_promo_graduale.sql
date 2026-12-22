-- =====================================================================
-- Jampa: due tipi di promozione.
-- «Sul momento»: parte subito verso tutti (raggio, comune, provincia,
-- regione o tutta Italia).
-- «A tempo»: arriva a chi è o passa entro il raggio, finché finisce il
-- numero di notifiche scelto dal negoziante (tetto) o la validità.
-- Da lanciare dopo 11_play_store.sql. Si può rilanciare senza danni.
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
