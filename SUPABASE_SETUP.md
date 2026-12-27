# 365 Days of Becoming

A lightweight learning community for the 2027 journey. The public site is hosted on GitHub Pages; Supabase provides member authentication and the learning database.

## Current platform features

- Member registration and sign-in (email/password).
- Guided lesson pages loaded from Supabase.
- A first sample lesson and five-question knowledge check for January's AI literacy theme, with a curated video, official learning websites and an interactive practice resource.
- Automatic quiz marking inside a protected PostgreSQL function. Correct answers are stored in a non-exposed schema and are not sent to the browser before submission.
- Private quiz score history and lesson completion records.
- A private member-to-admin message inbox.

## Supabase setup

1. Open the Supabase project at `https://supabase.com/dashboard/project/idyywtvydrlyxdpbhttf`.
2. Open **SQL Editor** and create a new query.
3. Copy and run the complete file `supabase/migrations/001_initial_learning_platform.sql`.
4. In **Authentication → URL Configuration**, add the live site URL to the allowed redirect URLs:
   `https://auraprime-bot.github.io/365-days-of-becoming/`
5. In **Authentication → Providers → Email**, keep email/password enabled. For public sign-ups, email confirmation is recommended. Configure a custom SMTP provider before relying on high-volume email delivery; the default service has sending limits.
6. Create your own member account on the website. Confirm the email if Supabase asks you to.
7. In the Supabase SQL Editor, grant your account the administrator role by running the following statement after replacing the email address:
   ```sql
   update public.profiles
   set role = 'admin'
   where id = (
     select id from auth.users
     where email = 'YOUR_LOGIN_EMAIL'
   );
   ```
8. Sign out and sign back in so the site reloads your admin role.

## Important security notes

- The website contains only the Supabase project URL and **publishable** key. A publishable key is intended for browser use; database security depends on the Row Level Security policies in the migration.
- Never put a Supabase secret key or service-role key in this repository, website JavaScript, screenshots, or public messages. Rotate any secret key that has been exposed.
- Members can read published learning content, but can only read their own profile, progress, attempts and messages. Admin-only policies protect the inbox and content management.
- Quiz answer keys live in the non-exposed `private` schema. The `submit_365_quiz` database function grades answers and returns feedback after submission.
- Collect only the information needed to operate the learning community. Do not request passwords, home addresses, phone numbers or other sensitive details in message forms.

## Publishing additional lessons and quizzes

The first migration seeds one example lesson and quiz. Additional content should be created by an administrator in Supabase using the same structure:
- Add a row to `public.lessons` with `published = false` while drafting; set it to `true` only after reviewing it. Attach resource links in `video_resources`, `website_resources` and `practice_resources` as JSON arrays. Each item should include a title, HTTPS URL, short description, type and whether it is free.
- Add its quiz in `public.quizzes`, then questions in `public.quiz_questions`.
- Add each correct answer and explanation to `private.quiz_answer_keys` using the matching question UUID.
- Publish the quiz only after all questions and answer keys are ready.

Do not put correct answers in the public `quiz_questions` table or in frontend code. Resource links are opened in a new tab; use official, age-appropriate, beginner-friendly resources and check links and pricing before publishing.

## Local development

The site is a static `index.html` page. Open it with a local static server for testing; Supabase Auth redirect settings must include the local development URL if you test email confirmation locally.

## Hosting

GitHub Pages deploys from the repository's Pages workflow. Changes on the `main` branch are live after the workflow succeeds. This work is staged on the `supabase-learning-platform` branch for review and has not been merged to `main`.
