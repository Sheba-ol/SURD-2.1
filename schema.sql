-- ============================================================
-- SURD schema — run this once in Supabase SQL Editor
-- (Dashboard → SQL Editor → New query → paste all → Run)
-- ============================================================

-- Profiles: one row per signed-up user, mirrors auth.users
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default 'New User',
  handle text unique not null,
  color text default 'linear-gradient(135deg,#4D7CE8,#4DE8A0)',
  bio text default '',
  created_at timestamptz default now()
);

alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles add column if not exists status_text text;

-- Posts
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete cascade,
  text text default '',
  media_url text,
  media_type text, -- 'image' | 'video' | null
  created_at timestamptz default now()
);

alter table public.posts add column if not exists shared_post_id uuid references public.posts(id) on delete cascade;

-- Likes
create table if not exists public.likes (
  post_id uuid references public.posts(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  created_at timestamptz default now(),
  primary key (post_id, user_id)
);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.posts(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  text text not null,
  created_at timestamptz default now()
);

create table if not exists public.follows (
  follower_id uuid references public.profiles(id) on delete cascade,
  following_id uuid references public.profiles(id) on delete cascade,
  created_at timestamptz default now(),
  primary key (follower_id, following_id)
);

-- Stories (24h expiring)
create table if not exists public.stories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete cascade,
  text text default '',
  media_url text,
  media_type text,
  created_at timestamptz default now()
);

-- Chats (1:1 for now)
create table if not exists public.chats (
  id uuid primary key default gen_random_uuid(),
  user_a uuid references public.profiles(id) on delete cascade,
  user_b uuid references public.profiles(id) on delete cascade,
  created_at timestamptz default now(),
  unique (user_a, user_b)
);

-- Messages
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid references public.chats(id) on delete cascade,
  sender_id uuid references public.profiles(id) on delete cascade,
  text text default '',
  media_url text,
  media_type text,
  created_at timestamptz default now()
);

alter table public.messages add column if not exists reply_to_id uuid references public.messages(id) on delete set null;

create table if not exists public.message_reactions (
  id uuid primary key default gen_random_uuid(),
  message_id uuid references public.messages(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  emoji text not null,
  created_at timestamptz default now(),
  unique(message_id, user_id, emoji)
);

-- Reports (for admin panel)
create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  type text not null, -- 'post' | 'user' | 'message'
  target_id text not null,
  reason text,
  status text default 'open',
  created_at timestamptz default now()
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  message text not null,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz default now()
);

create table if not exists public.activity_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid references public.profiles(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete cascade,
  type text not null,
  post_id uuid references public.posts(id) on delete cascade,
  read boolean default false,
  created_at timestamptz default now()
);

-- Admins allowlist (simple: list of user ids who can see /admin)
create table if not exists public.admins (
  user_id uuid primary key references public.profiles(id) on delete cascade
);

-- ============================================================
-- Row Level Security
-- ============================================================
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
alter table public.follows enable row level security;
alter table public.stories enable row level security;
alter table public.chats enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.reports enable row level security;
alter table public.notifications enable row level security;
alter table public.activity_notifications enable row level security;
alter table public.admins enable row level security;

-- Profiles: anyone logged in can read all profiles; only owner can update their own
create policy "profiles are viewable by everyone" on public.profiles for select using (true);
create policy "users can update own profile" on public.profiles for update using (auth.uid() = id);
create policy "users can insert own profile" on public.profiles for insert with check (auth.uid() = id);

-- Posts: everyone can read; only author can insert/delete their own
create policy "posts viewable by everyone" on public.posts for select using (true);
create policy "users insert own posts" on public.posts for insert with check (auth.uid() = user_id);
create policy "users delete own posts" on public.posts for delete using (auth.uid() = user_id);

-- Likes
create policy "likes viewable by everyone" on public.likes for select using (true);
create policy "users manage own likes" on public.likes for insert with check (auth.uid() = user_id);
create policy "users remove own likes" on public.likes for delete using (auth.uid() = user_id);

-- Comments
create policy "comments viewable by everyone" on public.comments for select using (true);
create policy "users insert own comments" on public.comments for insert with check (auth.uid() = user_id);
create policy "users delete own comments" on public.comments for delete using (auth.uid() = user_id);

-- Follows
create policy "follows viewable by everyone" on public.follows for select using (true);
create policy "users manage own follows" on public.follows for insert with check (auth.uid() = follower_id);
create policy "users remove own follows" on public.follows for delete using (auth.uid() = follower_id);

-- Stories
create policy "stories viewable by everyone" on public.stories for select using (true);
create policy "users insert own stories" on public.stories for insert with check (auth.uid() = user_id);
create policy "users delete own stories" on public.stories for delete using (auth.uid() = user_id);

-- Chats: only members can see their chat
create policy "members can view their chats" on public.chats for select
  using (auth.uid() = user_a or auth.uid() = user_b);
create policy "users can create chats they belong to" on public.chats for insert
  with check (auth.uid() = user_a or auth.uid() = user_b);

-- Messages: only chat members can read/write
create policy "members can view messages" on public.messages for select
  using (
    exists (
      select 1 from public.chats c
      where c.id = chat_id and (c.user_a = auth.uid() or c.user_b = auth.uid())
    )
  );
create policy "members can send messages" on public.messages for insert
  with check (
    auth.uid() = sender_id and
    exists (
      select 1 from public.chats c
      where c.id = chat_id and (c.user_a = auth.uid() or c.user_b = auth.uid())
    )
  );

-- Message reactions: chat members can read/manage their reactions
create policy "chat members can view reactions" on public.message_reactions for select
  using (
    exists (
      select 1 from public.messages m
      join public.chats c on c.id = m.chat_id
      where m.id = message_id and (c.user_a = auth.uid() or c.user_b = auth.uid())
    )
  );
create policy "chat members can react" on public.message_reactions for insert
  with check (
    auth.uid() = user_id and
    exists (
      select 1 from public.messages m
      join public.chats c on c.id = m.chat_id
      where m.id = message_id and (c.user_a = auth.uid() or c.user_b = auth.uid())
    )
  );
create policy "users can remove own reactions" on public.message_reactions for delete
  using (auth.uid() = user_id);

-- Reports: any logged-in user can file; only admins can read/update
create policy "users can file reports" on public.reports for insert with check (auth.uid() is not null);
create policy "admins can view reports" on public.reports for select
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));
create policy "admins can update reports" on public.reports for update
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- Global notifications
create policy "notifications viewable by everyone" on public.notifications for select using (true);
create policy "admins can create notifications" on public.notifications for insert
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));
create policy "admins can delete notifications" on public.notifications for delete
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- Activity notifications are private to the recipient
create policy "users view own activity" on public.activity_notifications for select
  using (auth.uid() = recipient_id);
create policy "users create activity" on public.activity_notifications for insert
  with check (auth.uid() = actor_id);
create policy "users update own activity" on public.activity_notifications for update
  using (auth.uid() = recipient_id);

-- Admins table: only admins can see who else is admin
create policy "admins can view admin list" on public.admins for select
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- Admin override: let admins delete/moderate any post
create policy "admins can delete any post" on public.posts for delete
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- ============================================================
-- Auto-create a profile row when someone signs up
-- ============================================================
create or replace function public.handle_new_user()
returns trigger as $$
declare
  profile_handle text;
begin
  profile_handle := coalesce(new.raw_user_meta_data->>'handle',
    '@' || split_part(new.email,'@',1) || substr(new.id::text,1,4));
  while exists (select 1 from public.profiles p where p.handle = profile_handle) loop
    profile_handle := profile_handle || '_' || substr(new.id::text,1,4);
  end loop;
  insert into public.profiles (id, name, handle)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)),
    profile_handle
  );
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- ============================================================
-- Storage bucket policies (bucket must be named "media", created via dashboard)
-- ============================================================
create policy "media is publicly readable"
  on storage.objects for select
  using (bucket_id = 'media');

create policy "authenticated users can upload media"
  on storage.objects for insert
  with check (bucket_id = 'media' and auth.uid() is not null);

create policy "users can delete own media"
  on storage.objects for delete
  using (bucket_id = 'media' and owner = auth.uid());

-- ============================================================
-- To make yourself an admin after signing up, run (with your real user id):
-- insert into public.admins (user_id) values ('YOUR-USER-UUID-HERE');
-- You can find your user id in Authentication -> Users after you sign up.
-- ============================================================
