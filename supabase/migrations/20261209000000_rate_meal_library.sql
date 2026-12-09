-- rate_meal for LIBRARY recipes (household_id is null).
-- Cooking a global library recipe and saving the rating failed with 'not_member', because the
-- history row needs a household and library recipes have none. The app now passes the active
-- household (p_household); household recipes keep using their own household as before.
-- Old 4-argument calls (v1.0 app) still work: p_household defaults to null.

drop function if exists public.rate_meal(uuid, text, text[], text);

create or replace function public.rate_meal(
  p_recipe uuid,
  p_rating text,
  p_feedback text[] default '{}',
  p_notes text default null,
  p_household uuid default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare r recipes; h meal_history; hh uuid;
begin
  select * into r from recipes where id = p_recipe;
  if not found then raise exception 'not_found'; end if;
  hh := coalesce(r.household_id, p_household);
  if hh is null then raise exception 'not_member'; end if;
  perform private.require_member(hh);
  if p_rating not in ('love','ok','never') then raise exception 'rating_invalid'; end if;
  insert into meal_history (household_id, recipe_id, recipe_title, cooked_by, rating, feedback, notes)
  values (hh, r.id, r.title, auth.uid(), p_rating, coalesce(p_feedback, '{}'), nullif(trim(coalesce(p_notes,'')), ''))
  returning * into h;
  return to_jsonb(h);
end $$;

grant execute on function public.rate_meal(uuid, text, text[], text, uuid) to authenticated;
