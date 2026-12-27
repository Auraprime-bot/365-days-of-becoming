-- 365 Days of Becoming: Supabase foundation
-- Run once in Supabase SQL Editor. Never put a Supabase secret/service-role key in the website.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Member' check (char_length(display_name) between 1 and 60),
  role text not null default 'member' check (role in ('member','admin')),
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(nullif(left(trim(new.raw_user_meta_data->>'display_name'), 60), ''), 'Member')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_365 on auth.users;
create trigger on_auth_user_created_365
after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.is_365_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;

revoke all on function public.is_365_admin() from public;
grant execute on function public.is_365_admin() to authenticated;

create table if not exists public.lessons (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  title text not null,
  month_number int not null check (month_number between 1 and 12),
  day_number int check (day_number between 1 and 31),
  summary text not null default '',
  objectives jsonb not null default '[]'::jsonb,
  lesson_content text not null default '',
  activity text not null default '',
  resource_url text,
  video_resources jsonb not null default '[]'::jsonb,
  website_resources jsonb not null default '[]'::jsonb,
  practice_resources jsonb not null default '[]'::jsonb,
  published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.lessons add column if not exists video_resources jsonb not null default '[]'::jsonb;
alter table public.lessons add column if not exists website_resources jsonb not null default '[]'::jsonb;
alter table public.lessons add column if not exists practice_resources jsonb not null default '[]'::jsonb;

create table if not exists public.quizzes (
  id uuid primary key default gen_random_uuid(),
  lesson_id uuid not null references public.lessons(id) on delete cascade,
  title text not null,
  instructions text not null default 'Choose the best answer.',
  published boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.quiz_questions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  question_text text not null,
  options jsonb not null,
  points int not null default 1 check (points between 1 and 20),
  position int not null default 1,
  unique (quiz_id, position)
);

-- This schema is deliberately not exposed through the Supabase Data API.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.quiz_answer_keys (
  question_id uuid primary key references public.quiz_questions(id) on delete cascade,
  correct_option text not null,
  explanation text not null default ''
);
revoke all on all tables in schema private from public, anon, authenticated;

create table if not exists public.quiz_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  score int not null,
  max_score int not null,
  answers jsonb not null default '{}'::jsonb,
  feedback jsonb not null default '[]'::jsonb,
  submitted_at timestamptz not null default now()
);

create table if not exists public.lesson_progress (
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson_id uuid not null references public.lessons(id) on delete cascade,
  status text not null default 'started' check (status in ('started','completed')),
  updated_at timestamptz not null default now(),
  primary key (user_id, lesson_id)
);

create table if not exists public.member_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  subject text not null check (char_length(subject) between 1 and 120),
  message text not null check (char_length(message) between 1 and 3000),
  status text not null default 'unread' check (status in ('unread','read','replied')),
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.lessons enable row level security;
alter table public.quizzes enable row level security;
alter table public.quiz_questions enable row level security;
alter table public.quiz_attempts enable row level security;
alter table public.lesson_progress enable row level security;
alter table public.member_messages enable row level security;

drop policy if exists "profile self or admin read" on public.profiles;
create policy "profile self or admin read" on public.profiles for select to authenticated
using (id = (select auth.uid()) or (select public.is_365_admin()));

drop policy if exists "profile self or admin update" on public.profiles;
create policy "profile self or admin update" on public.profiles for update to authenticated
using (id = (select auth.uid()) or (select public.is_365_admin()))
with check (id = (select auth.uid()) or (select public.is_365_admin()));

-- Members may update only their display name; role cannot be changed from the client.
revoke update on public.profiles from anon, authenticated;
grant update (display_name) on public.profiles to authenticated;

drop policy if exists "published lessons visible" on public.lessons;
create policy "published lessons visible" on public.lessons for select to anon, authenticated
using (published = true or (select public.is_365_admin()));
drop policy if exists "admins manage lessons" on public.lessons;
create policy "admins manage lessons" on public.lessons for all to authenticated
using ((select public.is_365_admin())) with check ((select public.is_365_admin()));

drop policy if exists "published quizzes visible" on public.quizzes;
create policy "published quizzes visible" on public.quizzes for select to anon, authenticated
using ((published = true and exists (
  select 1 from public.lessons l where l.id = lesson_id and l.published = true
)) or (select public.is_365_admin()));
drop policy if exists "admins manage quizzes" on public.quizzes;
create policy "admins manage quizzes" on public.quizzes for all to authenticated
using ((select public.is_365_admin())) with check ((select public.is_365_admin()));

drop policy if exists "questions for published quizzes visible" on public.quiz_questions;
create policy "questions for published quizzes visible" on public.quiz_questions for select to anon, authenticated
using (exists (select 1 from public.quizzes q where q.id = quiz_id and q.published = true)
  or (select public.is_365_admin()));
drop policy if exists "admins manage questions" on public.quiz_questions;
create policy "admins manage questions" on public.quiz_questions for all to authenticated
using ((select public.is_365_admin())) with check ((select public.is_365_admin()));

drop policy if exists "attempts own or admin read" on public.quiz_attempts;
create policy "attempts own or admin read" on public.quiz_attempts for select to authenticated
using (user_id = (select auth.uid()) or (select public.is_365_admin()));

drop policy if exists "progress own or admin read" on public.lesson_progress;
create policy "progress own or admin read" on public.lesson_progress for select to authenticated
using (user_id = (select auth.uid()) or (select public.is_365_admin()));
drop policy if exists "progress own insert" on public.lesson_progress;
create policy "progress own insert" on public.lesson_progress for insert to authenticated
with check (user_id = (select auth.uid()));
drop policy if exists "progress own update" on public.lesson_progress;
create policy "progress own update" on public.lesson_progress for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

drop policy if exists "message sender or admin read" on public.member_messages;
create policy "message sender or admin read" on public.member_messages for select to authenticated
using (sender_id = (select auth.uid()) or (select public.is_365_admin()));
drop policy if exists "member send own message" on public.member_messages;
create policy "member send own message" on public.member_messages for insert to authenticated
with check (sender_id = (select auth.uid()));
drop policy if exists "admin manage messages" on public.member_messages;
create policy "admin manage messages" on public.member_messages for update to authenticated
using ((select public.is_365_admin())) with check ((select public.is_365_admin()));

grant select on public.lessons, public.quizzes, public.quiz_questions to anon, authenticated;
grant select on public.profiles, public.quiz_attempts, public.lesson_progress, public.member_messages to authenticated;
grant insert, update on public.lesson_progress to authenticated;
grant insert on public.member_messages to authenticated;
grant insert, select on public.profiles to authenticated;

-- Grading happens inside PostgreSQL. Correct answers and explanations are never sent to the browser before submission.
create or replace function public.submit_365_quiz(p_quiz_id uuid, p_answers jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_question record;
  v_selected text;
  v_score int := 0;
  v_max int := 0;
  v_feedback jsonb := '[]'::jsonb;
  v_attempt_id uuid;
begin
  if v_user is null then
    raise exception 'You must sign in before submitting a quiz.';
  end if;
  if jsonb_typeof(p_answers) <> 'object' then
    raise exception 'Answers must be an object keyed by question ID.';
  end if;
  if not exists (
    select 1 from public.quizzes q
    join public.lessons l on l.id = q.lesson_id
    where q.id = p_quiz_id and q.published = true and l.published = true
  ) then
    raise exception 'This quiz is not available.';
  end if;

  for v_question in
    select qq.id, qq.question_text, qq.options, qq.points,
           ak.correct_option, ak.explanation
    from public.quiz_questions qq
    join private.quiz_answer_keys ak on ak.question_id = qq.id
    where qq.quiz_id = p_quiz_id
    order by qq.position
  loop
    v_max := v_max + v_question.points;
    v_selected := p_answers->>v_question.id::text;
    if v_selected = v_question.correct_option then
      v_score := v_score + v_question.points;
    end if;
    v_feedback := v_feedback || jsonb_build_array(jsonb_build_object(
      'question_id', v_question.id,
      'question', v_question.question_text,
      'selected', v_selected,
      'correct_option', v_question.correct_option,
      'is_correct', v_selected = v_question.correct_option,
      'explanation', v_question.explanation,
      'points', v_question.points
    ));
  end loop;

  if v_max = 0 then raise exception 'This quiz has no questions yet.'; end if;

  insert into public.quiz_attempts(user_id, quiz_id, score, max_score, answers, feedback)
  values (v_user, p_quiz_id, v_score, v_max, p_answers, v_feedback)
  returning id into v_attempt_id;

  return jsonb_build_object(
    'attempt_id', v_attempt_id,
    'score', v_score,
    'max_score', v_max,
    'percentage', round((v_score::numeric / v_max::numeric) * 100, 1),
    'feedback', v_feedback
  );
end;
$$;

revoke all on function public.submit_365_quiz(uuid, jsonb) from public, anon;
grant execute on function public.submit_365_quiz(uuid, jsonb) to authenticated;

-- Seed a first sample lesson and quiz. Admins can add the rest after setup.
with lesson_row as (
  insert into public.lessons(slug,title,month_number,day_number,summary,objectives,lesson_content,activity,video_resources,website_resources,practice_resources,published)
  values (
    'day-001-what-is-ai',
    'Day 1: What is Artificial Intelligence?',
    1, 1,
    'Understand what AI is, what it can do, and why human judgement still matters.',
    '["Define artificial intelligence in simple terms","Identify two everyday examples of AI","Explain one limitation of AI and why outputs should be checked"]'::jsonb,
    E'Artificial intelligence (AI) is a broad area of computing focused on building systems that perform tasks commonly associated with human intelligence, such as recognising patterns, understanding language, making predictions and generating content.\n\nAI is already used in maps, translation, recommendation systems, spam filters and writing assistants. Different AI systems work in different ways; not every automated tool is AI.\n\nAI can be useful, but it can also make mistakes, reflect bias or produce confident-sounding information that is not true. Treat AI as an assistant, not an unquestionable authority. Check important claims against reliable sources and never share private information unnecessarily.',
    E'Find one AI-powered feature you have encountered (for example, a map route suggestion or a translation tool). Write down what task it helps with and one thing a person should still check.',
    '[{"title":"Introduction to Artificial Intelligence | Google AI Essentials","url":"https://www.youtube.com/watch?v=bknUn7yMwNI","description":"A beginner-friendly video introducing AI, machine learning and generative AI.","type":"video","free":true}]'::jsonb,
    '[{"title":"Google AI Skills","url":"https://ai.google/learn-ai-skills/","description":"Official beginner resources, short courses and AI explainers from Google.","type":"website","free":true},{"title":"Elements of AI","url":"https://www.elementsofai.com/","description":"A free self-paced introduction to AI created by MinnaLearn and the University of Helsinki.","type":"course","free":true},{"title":"Grow with Google — Sub-Saharan Africa AI Skills","url":"https://grow.google/intl/ssa-en/ai-skills/","description":"AI learning resources and practical digital skills for learners in Sub-Saharan Africa.","type":"website","free":true}]'::jsonb,
    '[{"title":"Google AI Experiments","url":"https://experiments.withgoogle.com/collection/ai","description":"Explore interactive demonstrations that make AI concepts easier to understand.","type":"interactive","free":true}]'::jsonb,
    true
  )
  on conflict (slug) do update set
    title=excluded.title, summary=excluded.summary, objectives=excluded.objectives,
    lesson_content=excluded.lesson_content, activity=excluded.activity, video_resources=excluded.video_resources, website_resources=excluded.website_resources, practice_resources=excluded.practice_resources, published=true
  returning id
),
quiz_row as (
  insert into public.quizzes(lesson_id,title,instructions,published)
  select id,'Day 1 Knowledge Check','Choose the best answer for each question. Your score and explanations will appear after submission.',true from lesson_row
  returning id
),
q as (
  insert into public.quiz_questions(quiz_id,question_text,options,points,position)
  select quiz_row.id, x.question, x.options::jsonb, 1, x.position
  from quiz_row
  cross join (values
    (1,'Which statement best describes artificial intelligence?','{"A":"Any electronic device","B":"Computer systems designed to perform tasks associated with human intelligence","C":"A human brain inside a computer","D":"A website with animations"}'),
    (2,'Which is a common example of AI?','{"A":"A paper notebook","B":"A plain light switch","C":"A translation system that processes language","D":"A wooden ruler"}'),
    (3,'Why should AI-generated information be checked?','{"A":"AI never makes mistakes","B":"AI can produce inaccurate or biased outputs","C":"Checking makes AI faster","D":"AI always uses the newest facts"}'),
    (4,'What is a responsible way to use an AI assistant?','{"A":"Share passwords so it can help","B":"Accept every answer without checking","C":"Use it as support and verify important claims","D":"Let it make every decision"}'),
    (5,'Which statement is most accurate?','{"A":"Every automated tool is AI","B":"AI systems all work in exactly the same way","C":"AI is useful but has limitations","D":"AI always understands context perfectly"}')
  ) as x(position,question,options)
  returning id,position
)
insert into private.quiz_answer_keys(question_id,correct_option,explanation)
select q.id, a.correct_option, a.explanation
from q
join (values
  (1,'B','AI refers to computing systems designed to perform tasks commonly associated with human intelligence.'),
  (2,'C','Language translation systems can use AI to interpret and generate language.'),
  (3,'B','AI systems can make errors or reflect bias, so important information needs verification.'),
  (4,'C','Responsible use combines AI assistance with human judgement and fact-checking.'),
  (5,'C','AI can be useful, but it is not perfect and should be used thoughtfully.')
) as a(position,correct_option,explanation) on a.position=q.position
on conflict (question_id) do update set correct_option=excluded.correct_option, explanation=excluded.explanation;

-- After your first account is created, run this once in SQL Editor to grant admin access:
-- update public.profiles set role = 'admin' where id = (select id from auth.users where email = 'YOUR_LOGIN_EMAIL');
