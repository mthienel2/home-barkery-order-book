-- Crumb — initial schema (Phase 1, with Phase 2/3 tables stubbed so the storefront needs no migration of existing data).
-- Every table carries bakery_id and is locked to its owner with RLS.
-- Ids are generated on the device (offline-first), so inserts always pass an id.
-- updated_at is set by the client and used for last-write-wins sync.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- bakeries
-- ---------------------------------------------------------------------------
create table public.bakeries (
  id                  uuid primary key default gen_random_uuid(),
  owner_user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name                text not null default '',
  slug                text unique check (slug is null or slug ~ '^[a-z0-9](?:[a-z0-9-]{1,38}[a-z0-9])?$'),
  logo_url            text,
  bio                 text not null default '',
  city                text not null default '',
  timezone            text not null default 'America/New_York',
  hourly_rate         numeric(10,2) not null default 25,
  margin_pct          numeric(5,4)  not null default 0.20,
  overhead_per_order  numeric(10,2) not null default 3,
  rounding_step       numeric(10,2) not null default 5,
  deposit_pct_default numeric(5,4)  not null default 0.50,
  balance_reminder_days int not null default 3,
  payment_handles     jsonb not null default '{}'::jsonb,
  theme               jsonb not null default '{}'::jsonb,
  plan                text  not null default 'pro' check (plan in ('pro', 'storefront', 'lapsed')),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create unique index bakeries_owner_idx on public.bakeries (owner_user_id); -- one bakery per baker

-- Ownership check used by every policy. SECURITY DEFINER + fixed search_path so it can read bakeries
-- without recursing through bakeries' own RLS; STABLE so Postgres caches it per statement.
create or replace function public.owns_bakery(p_bakery_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.bakeries b
    where b.id = p_bakery_id and b.owner_user_id = (select auth.uid())
  );
$$;
revoke all on function public.owns_bakery(uuid) from public, anon;
grant execute on function public.owns_bakery(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- costing library
-- ---------------------------------------------------------------------------
create table public.ingredients (
  id             uuid primary key,
  bakery_id      uuid not null references public.bakeries (id) on delete cascade,
  name           text not null,
  purchase_unit  text not null,
  purchase_qty   numeric(12,4) not null check (purchase_qty > 0),
  purchase_cost  numeric(10,2) not null check (purchase_cost >= 0),
  updated_at     timestamptz not null default now()
);

create table public.recipes (
  id          uuid primary key,
  bakery_id   uuid not null references public.bakeries (id) on delete cascade,
  name        text not null,
  yield_note  text not null default '',
  updated_at  timestamptz not null default now()
);

create table public.recipe_items (
  id             uuid primary key,
  bakery_id      uuid not null references public.bakeries (id) on delete cascade,
  recipe_id      uuid not null references public.recipes (id) on delete cascade,
  ingredient_id  uuid not null references public.ingredients (id) on delete cascade,
  qty            numeric(12,4) not null,
  unit           text not null,
  updated_at     timestamptz not null default now()
);

create table public.products (
  id                     uuid primary key,
  bakery_id              uuid not null references public.bakeries (id) on delete cascade,
  name                   text not null,
  category               text not null default 'cake',
  recipe_id              uuid references public.recipes (id) on delete set null,
  base_labor_h           numeric(6,2) not null default 2,
  packaging_cost         numeric(10,2) not null default 0,
  manual_ingredient_cost numeric(10,2) not null default 0,
  size_options           jsonb not null default '[]'::jsonb,
  flavor_options         jsonb not null default '[]'::jsonb,
  design_levels          jsonb not null default '[]'::jsonb,
  show_price             boolean not null default true,
  min_lead_days          int not null default 7,
  photo_urls             jsonb not null default '[]'::jsonb,
  is_public              boolean not null default false,
  updated_at             timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- customers & orders
-- ---------------------------------------------------------------------------
create table public.customers (
  id          uuid primary key,
  bakery_id   uuid not null references public.bakeries (id) on delete cascade,
  name        text not null,
  phone       text not null default '',
  email       text not null default '',
  allergies   text not null default '',
  birthday    date,
  notes       text not null default '',
  updated_at  timestamptz not null default now()
);

create table public.orders (
  id                uuid primary key,
  bakery_id         uuid not null references public.bakeries (id) on delete cascade,
  customer_id       uuid references public.customers (id) on delete set null,
  status            text not null default 'quoted'
                    check (status in ('inquiry','quoted','confirmed','in_progress','ready','completed','cancelled')),
  source            text not null default 'app' check (source in ('app','shop')),
  title             text not null default '',
  pickup_at         timestamptz not null,
  pickup_window_end timestamptz,
  fulfillment       text not null default 'pickup' check (fulfillment in ('pickup','delivery')),
  address           text not null default '',
  delivery_fee      numeric(10,2) not null default 0,
  servings          int,
  flavors           text not null default '',
  fillings          text not null default '',
  design_notes      text not null default '',
  notes             text not null default '',   -- internal notes, never shown to the customer
  allergens         text[] not null default '{}',
  dietary_flags     text[] not null default '{}',
  price_total       numeric(10,2) not null default 0,
  deposit_due       numeric(10,2) not null default 0,
  deposit_paid_at   timestamptz,
  balance_paid_at   timestamptz,
  payment_method    text,
  capacity_units    numeric(6,2) not null default 1,
  quote_snapshot    jsonb,                      -- the inputs and price shown when quoted
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index orders_bakery_pickup_idx on public.orders (bakery_id, pickup_at);
create index orders_customer_idx on public.orders (customer_id);

create table public.order_items (
  id          uuid primary key,
  bakery_id   uuid not null references public.bakeries (id) on delete cascade,
  order_id    uuid not null references public.orders (id) on delete cascade,
  product_id  uuid references public.products (id) on delete set null,
  options     jsonb not null default '{}'::jsonb,
  qty         int not null default 1 check (qty > 0),
  unit_price  numeric(10,2) not null default 0,
  updated_at  timestamptz not null default now()
);
create index order_items_order_idx on public.order_items (order_id);

create table public.order_photos (
  id            uuid primary key,
  bakery_id     uuid not null references public.bakeries (id) on delete cascade,
  order_id      uuid not null references public.orders (id) on delete cascade,
  storage_path  text not null,
  kind          text not null default 'inspiration' check (kind in ('inspiration','finished')),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index order_photos_order_idx on public.order_photos (order_id);

create table public.payments (
  id          uuid primary key,
  bakery_id   uuid not null references public.bakeries (id) on delete cascade,
  order_id    uuid not null references public.orders (id) on delete cascade,
  kind        text not null check (kind in ('deposit','balance','refund')),
  amount      numeric(10,2) not null check (amount >= 0),
  method      text not null,
  stripe_ref  text,                             -- Phase 3
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index payments_order_idx on public.payments (order_id);

-- ---------------------------------------------------------------------------
-- capacity
-- ---------------------------------------------------------------------------
create table public.capacity_rules (
  id            uuid primary key,
  bakery_id     uuid not null references public.bakeries (id) on delete cascade,
  scope         text not null check (scope in ('day','week','weekday')),
  weekday       int check (weekday between 1 and 7),
  limit_orders  int check (limit_orders >= 0),
  limit_units   numeric(6,2) check (limit_units >= 0),
  updated_at    timestamptz not null default now()
);

create table public.blackout_dates (
  id          uuid primary key,
  bakery_id   uuid not null references public.bakeries (id) on delete cascade,
  date        date not null,
  reason      text not null default '',
  updated_at  timestamptz not null default now(),
  unique (bakery_id, date)
);

-- ---------------------------------------------------------------------------
-- Phase 2 / billing
-- ---------------------------------------------------------------------------
create table public.drops (
  id            uuid primary key,
  bakery_id     uuid not null references public.bakeries (id) on delete cascade,
  title         text not null,
  opens_at      timestamptz not null,
  closes_at     timestamptz not null,
  pickup_slots  jsonb not null default '[]'::jsonb,
  max_orders    int,
  updated_at    timestamptz not null default now()
);

-- Mirrored from RevenueCat webhooks (service role only writes).
create table public.subscriptions (
  bakery_id    uuid primary key references public.bakeries (id) on delete cascade,
  entitlement  text not null,
  expires_at   timestamptz,
  source       text not null default 'revenuecat',
  updated_at   timestamptz not null default now()
);

-- Indexes on bakery_id for every RLS-filtered table.
create index ingredients_bakery_idx     on public.ingredients (bakery_id);
create index recipes_bakery_idx         on public.recipes (bakery_id);
create index recipe_items_bakery_idx    on public.recipe_items (bakery_id);
create index recipe_items_recipe_idx    on public.recipe_items (recipe_id);
create index recipe_items_ingredient_idx on public.recipe_items (ingredient_id);
create index products_bakery_idx        on public.products (bakery_id);
create index products_recipe_idx        on public.products (recipe_id);
create index customers_bakery_idx       on public.customers (bakery_id);
create index order_items_bakery_idx     on public.order_items (bakery_id);
create index order_items_product_idx    on public.order_items (product_id);
create index order_photos_bakery_idx    on public.order_photos (bakery_id);
create index payments_bakery_idx        on public.payments (bakery_id);
create index capacity_rules_bakery_idx  on public.capacity_rules (bakery_id);
create index drops_bakery_idx           on public.drops (bakery_id);

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------
alter table public.bakeries       enable row level security;
alter table public.ingredients    enable row level security;
alter table public.recipes        enable row level security;
alter table public.recipe_items   enable row level security;
alter table public.products       enable row level security;
alter table public.customers      enable row level security;
alter table public.orders         enable row level security;
alter table public.order_items    enable row level security;
alter table public.order_photos   enable row level security;
alter table public.payments       enable row level security;
alter table public.capacity_rules enable row level security;
alter table public.blackout_dates enable row level security;
alter table public.drops          enable row level security;
alter table public.subscriptions  enable row level security;

-- bakeries: owner only. Anonymous sessions count as authenticated users.
create policy "owner reads bakery"   on public.bakeries for select to authenticated using (owner_user_id = (select auth.uid()));
create policy "owner creates bakery" on public.bakeries for insert to authenticated with check (owner_user_id = (select auth.uid()));
create policy "owner updates bakery" on public.bakeries for update to authenticated
  using (owner_user_id = (select auth.uid())) with check (owner_user_id = (select auth.uid()));
create policy "owner deletes bakery" on public.bakeries for delete to authenticated using (owner_user_id = (select auth.uid()));

-- Every bakery-scoped table: full access to the owner's rows, nothing else.
do $$
declare t text;
begin
  foreach t in array array[
    'ingredients','recipes','recipe_items','products','customers','orders','order_items',
    'order_photos','payments','capacity_rules','blackout_dates','drops'
  ] loop
    execute format(
      'create policy "owner manages %1$s" on public.%1$I for all to authenticated
         using (public.owns_bakery(bakery_id)) with check (public.owns_bakery(bakery_id));', t);
  end loop;
end $$;

-- subscriptions: owner can read; only the service role (webhook) writes.
create policy "owner reads subscription" on public.subscriptions for select to authenticated using (public.owns_bakery(bakery_id));

-- plan is billing state: clients may not set it (the RevenueCat webhook does, as service role).
create or replace function public.protect_bakery_plan()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if coalesce((select auth.role()), '') <> 'service_role' then
    if tg_op = 'INSERT' then
      new.plan := 'pro';
    elsif new.plan is distinct from old.plan then
      new.plan := old.plan;
    end if;
  end if;
  return new;
end;
$$;
create trigger bakeries_protect_plan before insert or update on public.bakeries
  for each row execute function public.protect_bakery_plan();

-- ---------------------------------------------------------------------------
-- Storage: private bucket for order photos, path = <bakery_id>/<order_id>/<photo_id>.jpg
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('order-photos', 'order-photos', false, 5242880, array['image/jpeg','image/png','image/heic'])
on conflict (id) do nothing;

create policy "owner reads order photos" on storage.objects for select to authenticated
  using (bucket_id = 'order-photos' and public.owns_bakery(((storage.foldername(name))[1])::uuid));
create policy "owner uploads order photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'order-photos' and public.owns_bakery(((storage.foldername(name))[1])::uuid));
create policy "owner updates order photos" on storage.objects for update to authenticated
  using (bucket_id = 'order-photos' and public.owns_bakery(((storage.foldername(name))[1])::uuid));
create policy "owner deletes order photos" on storage.objects for delete to authenticated
  using (bucket_id = 'order-photos' and public.owns_bakery(((storage.foldername(name))[1])::uuid));

-- ---------------------------------------------------------------------------
-- Account deletion (App Store requirement): removes the bakery and every row under it.
-- Photos in storage and the auth user are removed by an Edge Function (week 5).
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_bakery()
returns void
language sql
security invoker
set search_path = ''
as $$
  delete from public.bakeries where owner_user_id = (select auth.uid());
$$;
revoke all on function public.delete_my_bakery() from public, anon;
grant execute on function public.delete_my_bakery() to authenticated;
