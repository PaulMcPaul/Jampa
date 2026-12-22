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
