-- =====================================================================
--  JAMPA - Miglioramenti dopo la prova del 21 dicembre 2026
--  Da incollare nell'editor SQL di Supabase e premere "Run" (una volta;
--  si può anche rilanciare senza problemi). Va lanciato DOPO 01_schema.sql.
--
--  1. Carosello della homepage con le foto e vicino a chi guarda
--  2. Foto della promozione
--  3. Storico promozioni del negoziante con aperture e acquisti
--  4. Negozi vicini per l'utente (anche senza notifiche)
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
