-- Fietsatelier: status per fiets voor de beheerpagina (/admin)
-- Plak dit in Supabase > SQL Editor > New query en klik op Run. Mag je meer dan eens draaien.

alter table public.bookings
  add column if not exists status text not null default 'gepland';

alter table public.bookings drop constraint if exists bookings_status_check;
alter table public.bookings
  add constraint bookings_status_check check (status in ('gepland', 'binnen', 'hersteld', 'opgehaald'));

-- Enkel beheerders mogen de status aanpassen, en enkel die kolom.
revoke update on public.bookings from anon, authenticated;
grant update (status) on public.bookings to authenticated;
drop policy if exists bookings_update on public.bookings;
create policy bookings_update on public.bookings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
