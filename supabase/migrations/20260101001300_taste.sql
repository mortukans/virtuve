-- 13 "Garšas tests" — an AI mood quiz. One member starts a test for a meal
-- (tonight/tomorrow); each member answers N AI-generated statements on a −2..+2
-- scale; the AI then reads everyone's answers and recommends ONE meal. Questions
-- are generated + the test created by the ai-taste-questions edge function
-- (service role); the result is written by ai-taste-result. These RPCs cover the
-- member-facing reads/writes (answer, fetch, active). Mirrors the voting feature.

create table public.taste_tests (
  id               uuid primary key default gen_random_uuid(),
  household_id     uuid not null references public.households (id) on delete cascade,
  created_by       uuid references auth.users (id) on delete set null,
  status           text not null default 'open',
  slot             text not null default 'tonight',
  num_questions    int not null default 8,
  questions        jsonb not null default '[]',   -- [{ text, axis }]
  result_recipe_id uuid references public.recipes (id) on delete set null,
  result_reason    text,
  created_at       timestamptz not null default now(),
  revealed_at      timestamptz,
  constraint taste_status_chk check (status in ('open','revealed','closed')),
  constraint taste_slot_chk check (slot in ('tonight','tomorrow'))
);
create index taste_tests_household_idx on public.taste_tests (household_id, created_at desc);

create table public.taste_answers (
  test_id      uuid not null references public.taste_tests (id) on delete cascade,
  user_id      uuid not null references auth.users (id) on delete cascade,
  answers      jsonb not null default '[]',   -- array of ints −2..+2, aligned to questions
  submitted_at timestamptz not null default now(),
  primary key (test_id, user_id)
);

-- Full client JSON for one test: questions, per-member answers (with names), and
-- the embedded result recipe once revealed.
create or replace function private.taste_json(p_test uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when t.id is null then null else jsonb_build_object(
    'id', t.id, 'household_id', t.household_id, 'created_by', t.created_by,
    'created_by_name', coalesce(
      (select coalesce(m.display_name, pr.display_name) from household_members m
         left join profiles pr on pr.id = m.user_id
        where m.household_id = t.household_id and m.user_id = t.created_by limit 1),
      'Mājinieks'),
    'status', t.status, 'slot', t.slot, 'num_questions', t.num_questions,
    'questions', t.questions,
    'result_recipe_id', t.result_recipe_id, 'result_reason', t.result_reason,
    'result_recipe', (select to_jsonb(r) from recipes r where r.id = t.result_recipe_id),
    'created_at', t.created_at, 'revealed_at', t.revealed_at,
    'answers', (select coalesce(jsonb_agg(jsonb_build_object(
                  'voter', a.user_id,
                  'voter_name', coalesce(m.display_name, pr.display_name, 'Mājinieks'),
                  'answers', a.answers) order by a.submitted_at), '[]')
                from taste_answers a
                left join household_members m on m.household_id = t.household_id and m.user_id = a.user_id
                left join profiles pr on pr.id = a.user_id
                where a.test_id = t.id)
  ) end
  from taste_tests t where t.id = p_test
$$;

create or replace function public.submit_taste_answers(p_test uuid, p_answers jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t taste_tests;
begin
  select * into t from taste_tests where id = p_test;
  if not found then raise exception 'not_found'; end if;
  perform private.require_member(t.household_id);
  if jsonb_typeof(p_answers) is distinct from 'array' then raise exception 'answers_invalid'; end if;
  insert into taste_answers (test_id, user_id, answers, submitted_at)
  values (p_test, auth.uid(), p_answers, now())
  on conflict (test_id, user_id) do update set answers = excluded.answers, submitted_at = now();
  return private.taste_json(p_test);
end $$;

create or replace function public.get_taste_test(p_test uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare hid uuid;
begin
  select household_id into hid from taste_tests where id = p_test;
  if hid is null then raise exception 'not_found'; end if;
  perform private.require_member(hid);
  return private.taste_json(p_test);
end $$;

create or replace function public.get_active_taste_test(p_household uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  perform private.require_member(p_household);
  select id into tid from taste_tests
   where household_id = p_household and status = 'open'
   order by created_at desc limit 1;
  if tid is null then return null; end if;
  return private.taste_json(tid);
end $$;

-- RLS: member-scoped SELECT only (writes go through the RPCs / service role).
alter table public.taste_tests   enable row level security;
alter table public.taste_answers enable row level security;
create policy p_taste_member on public.taste_tests
  for select using (private.is_member(household_id, auth.uid()));
create policy p_taste_answers_member on public.taste_answers
  for select using (exists (select 1 from public.taste_tests t where t.id = test_id and private.is_member(t.household_id, auth.uid())));

-- Realtime so members see a new test + incoming answers live.
do $$
declare tbl text;
begin
  foreach tbl in array array['taste_tests','taste_answers'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = tbl) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
    execute format('alter table public.%I replica identity full', tbl);
  end loop;
end $$;

-- Execute grants for the new member-facing RPCs (the blanket grant in migration 11
-- only covered functions that existed then; grant the new ones explicitly so we do
-- not re-expose handle_new_user()).
grant execute on function public.submit_taste_answers(uuid, jsonb) to authenticated;
grant execute on function public.get_taste_test(uuid) to authenticated;
grant execute on function public.get_active_taste_test(uuid) to authenticated;
