-- "Uz virtuvi" (stock bought shopping items) put everything in the fridge: salt and bread landed
-- in Ledusskapis. Store each item where its category belongs (same map as the native app's
-- FoodCategory.defaultLocation): frozen → freezer; dry goods, condiments, snacks, drinks, bread →
-- pantry; fresh food → fridge.
create or replace function public.stock_bought(p_household uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform private.require_member(p_household);
  insert into inventory_items (household_id, name, category, location, amount, source, added_by)
  select household_id, name, category,
         case
           when category = 'frozen' then 'freezer'
           when category in ('pantry_dry', 'condiments', 'snacks', 'drinks', 'bakery') then 'pantry'
           else 'fridge'
         end,
         'some', 'shopping', auth.uid()
  from shopping_items where household_id = p_household and status = 'bought';
  delete from shopping_items where household_id = p_household and status = 'bought';
  return private.inventory_json(p_household);
end $$;
