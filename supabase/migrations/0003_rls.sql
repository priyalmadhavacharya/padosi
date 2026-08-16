-- ============================================================================
-- LocalPulse → Supabase · Migration 0003 — Row Level Security
--
-- Every user-accessible table has RLS. The browser never bypasses these:
-- a malicious client can call the tables directly, but policies decide what
-- each role may see and mutate. Read RPCs (0002) are an additional, narrower
-- access path with explicit checks.
-- ============================================================================

-- Base grants (Supabase default privileges normally cover these, but be explicit).
grant usage on schema public to anon, authenticated;
grant select on all tables in schema public to anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;
-- Functions are called by the app only — the data RPCs require auth internally.
revoke execute on all functions in schema public from anon;
grant execute on all functions in schema public to authenticated;

-- ---------------------------------------------------------------------------
-- localities — public reference data
-- ---------------------------------------------------------------------------
alter table public.localities enable row level security;

drop policy if exists localities_read on public.localities;
create policy localities_read on public.localities
    for select using (true);

-- ---------------------------------------------------------------------------
-- profiles — own row + admin. Role/verification changes are admin-only via
-- the protect_profile_fields trigger.
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
    for select to authenticated
    using (id = auth.uid() or public.is_admin());

drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles
    for insert to authenticated
    with check (id = auth.uid() and role in ('individual', 'business', 'community'));

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
    for update to authenticated
    using (id = auth.uid() or public.is_admin())
    with check (id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------------
-- feed_posts — readable by all signed-in users; authors edit their own,
-- admins moderate everything.
-- ---------------------------------------------------------------------------
alter table public.feed_posts enable row level security;

drop policy if exists feed_posts_select on public.feed_posts;
create policy feed_posts_select on public.feed_posts
    for select to authenticated
    using (true);

drop policy if exists feed_posts_insert on public.feed_posts;
create policy feed_posts_insert on public.feed_posts
    for insert to authenticated
    with check (
        user_id = auth.uid()
        -- A "pulse", not a permanent post: clamp the lifetime to 48h.
        and expires_at > now()
        and expires_at <= now() + interval '48 hours'
    );

drop policy if exists feed_posts_update on public.feed_posts;
create policy feed_posts_update on public.feed_posts
    for update to authenticated
    using (user_id = auth.uid() or public.is_admin())
    with check (user_id = auth.uid() or public.is_admin());

drop policy if exists feed_posts_delete on public.feed_posts;
create policy feed_posts_delete on public.feed_posts
    for delete to authenticated
    using (user_id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------------
-- feed_post_confirms — one vote per user per post (unique constraint)
-- ---------------------------------------------------------------------------
alter table public.feed_post_confirms enable row level security;

drop policy if exists feed_post_confirms_select on public.feed_post_confirms;
create policy feed_post_confirms_select on public.feed_post_confirms
    for select to authenticated
    using (true);

drop policy if exists feed_post_confirms_insert on public.feed_post_confirms;
create policy feed_post_confirms_insert on public.feed_post_confirms
    for insert to authenticated
    with check (
        user_id = auth.uid()
        -- Can't vote on a pulse that has already expired or been resolved.
        and exists (
            select 1 from public.feed_posts fp
            where fp.id = post_id and fp.expires_at > now() and not fp.resolved
        )
    );

-- ---------------------------------------------------------------------------
-- requests
-- ---------------------------------------------------------------------------
alter table public.requests enable row level security;

drop policy if exists requests_select on public.requests;
create policy requests_select on public.requests
    for select to authenticated
    using (true);

drop policy if exists requests_insert on public.requests;
create policy requests_insert on public.requests
    for insert to authenticated
    with check (user_id = auth.uid() and needed_by > now());

drop policy if exists requests_update on public.requests;
create policy requests_update on public.requests
    for update to authenticated
    using (user_id = auth.uid() or public.is_admin())
    with check (user_id = auth.uid() or public.is_admin());

drop policy if exists requests_delete on public.requests;
create policy requests_delete on public.requests
    for delete to authenticated
    using (user_id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------------
-- request_replies — guard_request_reply trigger blocks closed requests
-- ---------------------------------------------------------------------------
alter table public.request_replies enable row level security;

drop policy if exists request_replies_select on public.request_replies;
create policy request_replies_select on public.request_replies
    for select to authenticated
    using (true);

drop policy if exists request_replies_insert on public.request_replies;
create policy request_replies_insert on public.request_replies
    for insert to authenticated
    with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- provider_profiles
-- ---------------------------------------------------------------------------
alter table public.provider_profiles enable row level security;

drop policy if exists provider_profiles_select on public.provider_profiles;
create policy provider_profiles_select on public.provider_profiles
    for select to authenticated
    using (true);

drop policy if exists provider_profiles_insert on public.provider_profiles;
create policy provider_profiles_insert on public.provider_profiles
    for insert to authenticated
    with check (user_id = auth.uid());

drop policy if exists provider_profiles_update on public.provider_profiles;
create policy provider_profiles_update on public.provider_profiles
    for update to authenticated
    using (user_id = auth.uid() or public.is_admin())
    with check (user_id = auth.uid() or public.is_admin());

drop policy if exists provider_profiles_delete on public.provider_profiles;
create policy provider_profiles_delete on public.provider_profiles
    for delete to authenticated
    using (user_id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------------------
-- reviews — no self-review; one per reviewer per provider
-- ---------------------------------------------------------------------------
alter table public.reviews enable row level security;

drop policy if exists reviews_select on public.reviews;
create policy reviews_select on public.reviews
    for select to authenticated
    using (true);

drop policy if exists reviews_insert on public.reviews;
create policy reviews_insert on public.reviews
    for insert to authenticated
    with check (
        reviewer_id = auth.uid()
        and exists (
            select 1 from public.provider_profiles pp
            where pp.id = provider_id and pp.user_id <> auth.uid()
        )
    );

-- ---------------------------------------------------------------------------
-- conversations — participants only
-- ---------------------------------------------------------------------------
alter table public.conversations enable row level security;

drop policy if exists conversations_select on public.conversations;
create policy conversations_select on public.conversations
    for select to authenticated
    using (user_a_id = auth.uid() or user_b_id = auth.uid());

drop policy if exists conversations_insert on public.conversations;
create policy conversations_insert on public.conversations
    for insert to authenticated
    with check (user_a_id = auth.uid() or user_b_id = auth.uid());

-- ---------------------------------------------------------------------------
-- messages — sender must be a participant; readers must be a participant
-- ---------------------------------------------------------------------------
alter table public.messages enable row level security;

drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages
    for select to authenticated
    using (
        exists (
            select 1 from public.conversations c
            where c.id = conversation_id
              and (c.user_a_id = auth.uid() or c.user_b_id = auth.uid())
        )
    );

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages
    for insert to authenticated
    with check (
        sender_id = auth.uid()
        and exists (
            select 1 from public.conversations c
            where c.id = conversation_id
              and (c.user_a_id = auth.uid() or c.user_b_id = auth.uid())
        )
    );

-- ---------------------------------------------------------------------------
-- booking_requests — customer or the provider's owner
-- ---------------------------------------------------------------------------
alter table public.booking_requests enable row level security;

drop policy if exists booking_requests_select on public.booking_requests;
create policy booking_requests_select on public.booking_requests
    for select to authenticated
    using (
        customer_id = auth.uid()
        or exists (
            select 1 from public.provider_profiles pp
            where pp.id = provider_id and pp.user_id = auth.uid()
        )
    );

drop policy if exists booking_requests_insert on public.booking_requests;
create policy booking_requests_insert on public.booking_requests
    for insert to authenticated
    with check (
        customer_id = auth.uid()
        and exists (
            select 1 from public.provider_profiles pp
            where pp.id = provider_id and pp.user_id <> auth.uid()
        )
    );

drop policy if exists booking_requests_update on public.booking_requests;
create policy booking_requests_update on public.booking_requests
    for update to authenticated
    using (
        exists (
            select 1 from public.provider_profiles pp
            where pp.id = provider_id and pp.user_id = auth.uid()
        )
    )
    with check (
        exists (
            select 1 from public.provider_profiles pp
            where pp.id = provider_id and pp.user_id = auth.uid()
        )
    );

-- ---------------------------------------------------------------------------
-- reports — anyone may file one; only admins read/dismiss
-- ---------------------------------------------------------------------------
alter table public.reports enable row level security;

drop policy if exists reports_select on public.reports;
create policy reports_select on public.reports
    for select to authenticated
    using (public.is_admin());

drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports
    for insert to authenticated
    with check (reporter_id = auth.uid());

drop policy if exists reports_delete on public.reports;
create policy reports_delete on public.reports
    for delete to authenticated
    using (public.is_admin());

-- ---------------------------------------------------------------------------
-- Realtime — live feed + chat messages
-- ---------------------------------------------------------------------------
do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'feed_posts'
    ) then
        alter publication supabase_realtime add table public.feed_posts;
    end if;
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages'
    ) then
        alter publication supabase_realtime add table public.messages;
    end if;
end $$;
