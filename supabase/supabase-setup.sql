-- Fietsatelier: database voor reservaties (Supabase)
-- Plak dit volledige script in Supabase > SQL Editor > New query en klik op Run.
-- Pas EERST onderaan het e-mailadres van de beheerder aan.

create table if not exists public.bookings (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  owner       uuid not null default auth.uid(),
  hashes      text[] not null,
  name        text not null,
  email       text not null,
  gsm         text not null,
  problems    text[] not null default '{}',
  brakes      text[] not null default '{}',
  description text not null default '',
  photo       text not null default '',
  consent     jsonb not null default '{}',
  created_at  timestamptz not null default now()
);
create index if not exists bookings_date_idx on public.bookings(date);
create index if not exists bookings_owner_idx on public.bookings(owner);

create table if not exists public.config (
  id   int primary key check (id = 1),
  data jsonb not null default '{}'
);
insert into public.config values (1, '{"closed":[],"max":6,"days":{}}') on conflict (id) do nothing;

create table if not exists public.admins (email text primary key);

alter table public.bookings enable row level security;
alter table public.config   enable row level security;
alter table public.admins   enable row level security;

-- Is de ingelogde gebruiker een beheerder?
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((auth.jwt()->>'is_anonymous')::boolean, false) = false
     and exists (select 1 from admins where email = lower(auth.jwt()->>'email'));
$$;

-- Bezoekers zien enkel hun eigen reservaties; beheerders zien alles.
drop policy if exists bookings_select on public.bookings;
create policy bookings_select on public.bookings for select to authenticated
  using (owner = auth.uid() or public.is_admin());
drop policy if exists bookings_delete on public.bookings;
create policy bookings_delete on public.bookings for delete to authenticated
  using ((owner = auth.uid() and date > current_date) or public.is_admin());

drop policy if exists config_select on public.config;
create policy config_select on public.config for select to anon, authenticated using (true);
drop policy if exists config_insert on public.config;
create policy config_insert on public.config for insert to authenticated with check (public.is_admin());
drop policy if exists config_update on public.config;
create policy config_update on public.config for update to authenticated using (public.is_admin()) with check (public.is_admin());

-- Aantal reservaties per dag, zonder persoonsgegevens (voor de kalender).
create or replace function public.slot_counts(p_from date) returns table(d date, n int)
language sql stable security definer set search_path = public as $$
  select date, count(*)::int from bookings where date >= p_from group by date;
$$;

-- Reserveren: controleert lesdag, 24u-regel, volzet en 1 fiets per persoon per week.
create or replace function public.book(p_date date, p_hashes text[], p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  cfg jsonb; cap int; n int; wk date; new_id uuid; dow int;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if coalesce(array_length(p_hashes, 1), 0) <> 2 then raise exception 'bad hashes'; end if;
  dow := extract(isodow from p_date);
  if dow not in (1, 3, 6) or p_date > current_date + 100 then return jsonb_build_object('code', 'closed'); end if;
  if ((p_date + case when dow = 6 then time '09:00' else time '18:45' end) at time zone 'Europe/Brussels')
     - interval '24 hours' < now() then
    return jsonb_build_object('code', 'late');
  end if;
  wk := date_trunc('week', p_date)::date;
  perform pg_advisory_xact_lock(hashtext('fiets-' || wk));
  select data into cfg from config where id = 1;
  if coalesce(cfg->'closed', '[]'::jsonb) ? p_date::text then return jsonb_build_object('code', 'closed'); end if;
  cap := coalesce((cfg->'days'->>p_date::text)::int, (cfg->>'max')::int, 6);
  select count(*) into n from bookings where date = p_date;
  if n >= cap then return jsonb_build_object('code', 'full'); end if;
  if exists (select 1 from bookings where date between wk and wk + 6 and hashes && p_hashes) then
    return jsonb_build_object('code', 'week');
  end if;
  insert into bookings (date, owner, hashes, name, email, gsm, problems, brakes, description, photo, consent)
  values (
    p_date, auth.uid(), p_hashes,
    left(coalesce(p_data->>'name', ''), 100),
    left(lower(coalesce(p_data->>'email', '')), 200),
    left(coalesce(p_data->>'gsm', ''), 20),
    array(select left(x, 40) from jsonb_array_elements_text(coalesce(p_data->'problems', '[]'::jsonb)) x limit 20),
    array(select left(x, 40) from jsonb_array_elements_text(coalesce(p_data->'brakes', '[]'::jsonb)) x limit 20),
    left(coalesce(p_data->>'description', ''), 2000),
    left(coalesce(p_data->>'photo', ''), 400000),
    coalesce(p_data->'consent', '{}'::jsonb)
  ) returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id::text);
end;
$$;

-- Oude reservaties (en foto's) wissen, uiterlijk 7 dagen na de lesdag.
create or replace function public.purge_old(p_keep int default 7) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return; end if;
  delete from bookings where date < current_date - greatest(p_keep, 0);
end;
$$;

revoke all on function public.is_admin() from public;
revoke all on function public.slot_counts(date) from public;
revoke all on function public.book(date, text[], jsonb) from public;
revoke all on function public.purge_old(int) from public;
grant execute on function public.is_admin() to anon, authenticated;
grant execute on function public.slot_counts(date) to anon, authenticated;
grant execute on function public.book(date, text[], jsonb) to authenticated;
grant execute on function public.purge_old(int) to authenticated;

revoke all on public.bookings from anon, authenticated;
revoke all on public.admins from anon, authenticated;
grant select, delete on public.bookings to authenticated;
grant select on public.config to anon, authenticated;
grant insert, update on public.config to authenticated;

-- >>> PAS DIT AAN: e-mailadres van de beheerder (mag er meerdere toevoegen) <<<
insert into public.admins(email) values (lower('jouw-email@voorbeeld.be')) on conflict do nothing;
