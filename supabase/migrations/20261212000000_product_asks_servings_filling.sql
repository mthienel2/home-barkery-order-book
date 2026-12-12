-- "Other" products can opt in to asking for servings and a filling on the order form.
alter table public.products
  add column if not exists asks_servings boolean not null default false,
  add column if not exists asks_filling boolean not null default false;
