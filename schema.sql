-- Bottle Market backend for Supabase.
-- How to use: Supabase dashboard > SQL Editor > New query > paste this whole file > Run.
-- Safe to run again. It only adds or replaces things.
--
-- Before you run it: Authentication > Sign In / Providers > turn ON "Allow anonymous sign-ins".

-- 1. TABLES ----------------------------------------------------------------

create table if not exists public.profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 2 and 40),
  role         text not null default 'household'
               check (role in ('household','collector','venue','aggregator','agent','buying_centre','recycler')),
  area         text check (area is null or char_length(area) between 2 and 40),
  last_side    text not null default 'sell' check (last_side in ('sell','buy')),
  rating_dist  int[] not null default '{0,0,0,0,0}',   -- number of 1,2,3,4,5 star reviews. Set by a trigger only.
  created_at   timestamptz not null default now()
);

-- WhatsApp numbers live here. Nobody can read this table except the owner.
-- Other people get a number only through reveal_contact() below, which is rate limited and logged.
create table if not exists public.contacts (
  user_id  uuid primary key references public.profiles(id) on delete cascade,
  whatsapp text not null check (whatsapp ~ '^234[0-9]{10}$')
);

create table if not exists public.listings (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  side       text not null check (side in ('sell','buy')),
  role       text not null check (role in ('household','collector','venue','aggregator','agent','buying_centre','recycler')),
  colour     text not null check (colour in ('clear','coloured','mixed')),
  baled      boolean not null default false,
  qty_kg     numeric not null check (qty_kg >= 1 and qty_kg <= 50000),
  rate_kg    numeric not null check (rate_kg >= 10 and rate_kg <= 2000),
  area       text not null check (char_length(area) between 2 and 40),
  when_text  text check (when_text in ('Today','Tomorrow','This weekend')),
  conds      text[] not null default '{}' check (cardinality(conds) <= 4),
  note       text check (note is null or char_length(note) <= 140),
  photo_path text check (photo_path is null or char_length(photo_path) <= 200),
  status     text not null default 'live' check (status in ('live','pending','hidden')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days'
);
create index if not exists listings_feed_idx on public.listings (status, created_at desc);
create index if not exists listings_user_idx on public.listings (user_id, created_at desc);

create table if not exists public.reviews (
  id          uuid primary key default gen_random_uuid(),
  reviewer_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  profile_id  uuid not null references public.profiles(id) on delete cascade,
  stars       smallint not null check (stars between 1 and 5),
  tags        text[] not null default '{}'
              check (cardinality(tags) <= 5 and tags <@ array['Weight was fair','Paid on delivery','Clean and sorted','Showed up late','Price changed']::text[]),
  comment     text check (comment is null or char_length(comment) <= 200),
  created_at  timestamptz not null default now(),
  unique (reviewer_id, profile_id),
  check (reviewer_id <> profile_id)
);
create index if not exists reviews_profile_idx on public.reviews (profile_id, created_at desc);

-- One row each time someone taps "Message on WhatsApp". You can only review people you contacted.
create table if not exists public.contact_reveals (
  user_id    uuid not null references auth.users(id) on delete cascade,
  owner_id   uuid not null references public.profiles(id) on delete cascade,
  listing_id uuid references public.listings(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (user_id, listing_id)
);
create index if not exists reveals_user_idx on public.contact_reveals (user_id, created_at desc);
create index if not exists reveals_owner_idx on public.contact_reveals (user_id, owner_id);

create table if not exists public.reports (
  id          uuid primary key default gen_random_uuid(),
  listing_id  uuid not null references public.listings(id) on delete cascade,
  reporter_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  reason      text not null default 'wrong_or_fake' check (reason in ('wrong_or_fake','spam','abuse')),
  created_at  timestamptz not null default now(),
  unique (listing_id, reporter_id)
);

-- 2. TRIGGERS: checks that the browser cannot skip --------------------------

create or replace function public.listings_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.user_id := auth.uid();
  if new.user_id is null then raise exception 'Sign in first.'; end if;
  if (select count(*) from public.listings where user_id = new.user_id and created_at > now() - interval '24 hours') >= 8 then
    raise exception 'Limit reached: 8 posts in 24 hours.';
  end if;
  if (select count(*) from public.listings where user_id = new.user_id and status <> 'hidden' and expires_at > now()) >= 15 then
    raise exception 'Limit reached: 15 active listings. Delete one first.';
  end if;
  -- Normal prices go live at once. Odd prices wait for a person to check them.
  new.status     := case when new.rate_kg between 100 and 800 then 'live' else 'pending' end;
  new.created_at := now();
  new.expires_at := now() + interval '14 days';
  update public.profiles set last_side = new.side where id = new.user_id;
  return new;
end $$;
drop trigger if exists listings_before_insert on public.listings;
create trigger listings_before_insert before insert on public.listings
  for each row execute function public.listings_before_insert();

create or replace function public.refresh_rating(p uuid) returns void
language sql security definer set search_path = '' as $$
  update public.profiles set rating_dist = array[
    (select count(*) from public.reviews where profile_id = p and stars = 1)::int,
    (select count(*) from public.reviews where profile_id = p and stars = 2)::int,
    (select count(*) from public.reviews where profile_id = p and stars = 3)::int,
    (select count(*) from public.reviews where profile_id = p and stars = 4)::int,
    (select count(*) from public.reviews where profile_id = p and stars = 5)::int
  ] where id = p;
$$;
revoke all on function public.refresh_rating(uuid) from public, anon, authenticated;

create or replace function public.reviews_after_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op in ('UPDATE','DELETE') then perform public.refresh_rating(old.profile_id); end if;
  if tg_op in ('INSERT','UPDATE') then perform public.refresh_rating(new.profile_id); end if;
  return null;
end $$;
drop trigger if exists reviews_after_change on public.reviews;
create trigger reviews_after_change after insert or update or delete on public.reviews
  for each row execute function public.reviews_after_change();

create or replace function public.reviews_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.reviews where reviewer_id = auth.uid() and created_at > now() - interval '24 hours') >= 20 then
    raise exception 'Limit reached: 20 reviews in 24 hours.';
  end if;
  return new;
end $$;
drop trigger if exists reviews_before_insert on public.reviews;
create trigger reviews_before_insert before insert on public.reviews
  for each row execute function public.reviews_before_insert();

-- Three different people report a listing: it is hidden until you check it.
create or replace function public.reports_after_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.reports where listing_id = new.listing_id) >= 3 then
    update public.listings set status = 'hidden' where id = new.listing_id and status = 'live';
  end if;
  return null;
end $$;
drop trigger if exists reports_after_insert on public.reports;
create trigger reports_after_insert after insert on public.reports
  for each row execute function public.reports_after_insert();

-- 3. WHATSAPP NUMBER ON REQUEST ------------------------------------------------

create or replace function public.reveal_contact(p_listing uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_owner uuid; v_phone text;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  select user_id into v_owner from public.listings
   where id = p_listing and ((status = 'live' and expires_at > now()) or user_id = auth.uid());
  if v_owner is null then raise exception 'This listing is no longer available.'; end if;
  if v_owner <> auth.uid() then
    if not exists (select 1 from public.contact_reveals where user_id = auth.uid() and listing_id = p_listing) then
      if (select count(*) from public.contact_reveals where user_id = auth.uid() and created_at > now() - interval '1 hour') >= 30 then
        raise exception 'Too many contacts opened this hour. Try again later.';
      end if;
      insert into public.contact_reveals (user_id, owner_id, listing_id) values (auth.uid(), v_owner, p_listing);
    end if;
  end if;
  select whatsapp into v_phone from public.contacts where user_id = v_owner;
  return v_phone;
end $$;
revoke all on function public.reveal_contact(uuid) from public, anon;
grant execute on function public.reveal_contact(uuid) to authenticated;

-- 4. WHO CAN DO WHAT (row level security) -----------------------------------

alter table public.profiles        enable row level security;
alter table public.contacts        enable row level security;
alter table public.listings        enable row level security;
alter table public.reviews         enable row level security;
alter table public.contact_reveals enable row level security;
alter table public.reports         enable row level security;

revoke all on public.profiles, public.contacts, public.listings, public.reviews, public.contact_reveals, public.reports from anon, authenticated;

-- profiles: anyone reads. You create and edit only your own, and never your own rating.
grant select on public.profiles to anon, authenticated;
grant insert (id, display_name, role, area, last_side) on public.profiles to authenticated;
grant update (display_name, role, area, last_side)     on public.profiles to authenticated;
drop policy if exists profiles_read   on public.profiles;
drop policy if exists profiles_insert on public.profiles;
drop policy if exists profiles_update on public.profiles;
create policy profiles_read   on public.profiles for select to anon, authenticated using (true);
create policy profiles_insert on public.profiles for insert to authenticated with check (id = auth.uid());
create policy profiles_update on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- contacts: only the owner, never anyone else.
grant select, insert, delete on public.contacts to authenticated;
grant update (whatsapp)      on public.contacts to authenticated;
drop policy if exists contacts_own on public.contacts;
create policy contacts_own on public.contacts for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- listings: anyone reads live ones. Owners also see their own pending or hidden ones. Owners can delete.
grant select on public.listings to anon, authenticated;
grant insert (side, role, colour, baled, qty_kg, rate_kg, area, when_text, conds, note, photo_path) on public.listings to authenticated;
grant delete on public.listings to authenticated;
drop policy if exists listings_read   on public.listings;
drop policy if exists listings_insert on public.listings;
drop policy if exists listings_delete on public.listings;
create policy listings_read   on public.listings for select to anon, authenticated
  using ((status = 'live' and expires_at > now()) or user_id = auth.uid());
create policy listings_insert on public.listings for insert to authenticated with check (user_id = auth.uid());
create policy listings_delete on public.listings for delete to authenticated using (user_id = auth.uid());

-- reviews: anyone reads. You can review only people you contacted through the app, once each (you can edit).
grant select on public.reviews to anon, authenticated;
grant insert (reviewer_id, profile_id, stars, tags, comment) on public.reviews to authenticated;
grant update (stars, tags, comment) on public.reviews to authenticated;
grant delete on public.reviews to authenticated;
drop policy if exists reviews_read   on public.reviews;
drop policy if exists reviews_insert on public.reviews;
drop policy if exists reviews_update on public.reviews;
drop policy if exists reviews_delete on public.reviews;
create policy reviews_read   on public.reviews for select to anon, authenticated using (true);
create policy reviews_insert on public.reviews for insert to authenticated with check (
  reviewer_id = auth.uid() and profile_id <> auth.uid()
  and exists (select 1 from public.contact_reveals cr where cr.user_id = auth.uid() and cr.owner_id = profile_id));
create policy reviews_update on public.reviews for update to authenticated using (reviewer_id = auth.uid()) with check (reviewer_id = auth.uid());
create policy reviews_delete on public.reviews for delete to authenticated using (reviewer_id = auth.uid());

-- contact_reveals: you can read your own rows. Rows are written only by reveal_contact().
grant select on public.contact_reveals to authenticated;
drop policy if exists reveals_read on public.contact_reveals;
create policy reveals_read on public.contact_reveals for select to authenticated using (user_id = auth.uid());

-- reports: you can report a listing that is not yours. You can read your own reports.
grant select on public.reports to authenticated;
grant insert (listing_id, reporter_id, reason) on public.reports to authenticated;
drop policy if exists reports_read   on public.reports;
drop policy if exists reports_insert on public.reports;
create policy reports_read   on public.reports for select to authenticated using (reporter_id = auth.uid());
create policy reports_insert on public.reports for insert to authenticated with check (
  reporter_id = auth.uid()
  and not exists (select 1 from public.listings l where l.id = listing_id and l.user_id = auth.uid()));

-- 5. PHOTOS ------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('listing-photos', 'listing-photos', true, 307200, array['image/jpeg'])
on conflict (id) do update set public = true, file_size_limit = 307200, allowed_mime_types = array['image/jpeg'];

drop policy if exists "photos upload own folder" on storage.objects;
drop policy if exists "photos delete own"        on storage.objects;
create policy "photos upload own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'listing-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "photos delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'listing-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- 6. REALTIME ------------------------------------------------------------------

do $$
declare t text;
begin
  foreach t in array array['listings','profiles','reviews'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- 7. FOR YOU AS ADMIN (run in the SQL Editor when needed) -----------------------
--   Approve a listing held for review:   update public.listings set status = 'live' where id = '...';
--   Hide a bad listing:                  update public.listings set status = 'hidden' where id = '...';
--   See what is waiting:                 select id, role, area, qty_kg, rate_kg, status from public.listings where status <> 'live';
--   Ban a user (removes their posts):    delete from auth.users where id = '...';
