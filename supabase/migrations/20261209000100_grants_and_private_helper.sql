-- This project does not auto-grant table privileges to API roles, so grant them explicitly.
-- RLS still decides which rows each baker can touch.
grant select, insert, update, delete on
  public.bakeries, public.ingredients, public.recipes, public.recipe_items, public.products,
  public.customers, public.orders, public.order_items, public.order_photos, public.payments,
  public.capacity_rules, public.blackout_dates, public.drops
to authenticated;
grant select on public.subscriptions to authenticated;

-- Keep the RLS helper out of the exposed API schema (no /rpc/owns_bakery endpoint).
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;
alter function public.owns_bakery(uuid) set schema private;
