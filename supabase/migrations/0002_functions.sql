-- ============================================================================
-- LocalPulse → Supabase · Migration 0002 — helper functions, triggers, RPCs
--
-- Security model:
--  * Read RPCs are `security definer` with EXPLICIT authorization checks
--    (auth.uid(), role checks). They return fixed columns only — callers can
--    never widen the projection.
--  * Direct table access is additionally locked down by RLS (0003_rls.sql).
--  * `is_admin()` / `is_community()` are themselves `security definer` so RLS
--    policies can use them without recursion.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- helpers used by RLS policies + RPCs
-- ---------------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1 from public.profiles
        where id = auth.uid() and role = 'admin'
    );
$$;

create or replace function public.is_community()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1 from public.profiles
        where id = auth.uid() and role = 'community'
    );
$$;

-- True when the caller is Supabase's service_role (the dev seed script and
-- server-side tooling). Supabase/GoTrue sets the JWT role claim as the GUC
-- `request.jwt.claim.role` (plus the JSON form `request.jwt.claims`); the
-- legacy `request.jwt.role` name is accepted as a fallback for older setups.
create or replace function public.is_service_role()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(
        nullif(current_setting('request.jwt.claim.role', true), ''),
        nullif(current_setting('request.jwt.role', true), ''),
        nullif(coalesce(current_setting('request.jwt.claims', true), '{}')::jsonb ->> 'role', '')
    ) = 'service_role';
$$;

-- ---------------------------------------------------------------------------
-- auth triggers — keep profiles in sync with auth.users
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into public.profiles (id, email, full_name, role, phone, locality_id)
    values (
        new.id,
        new.email,
        coalesce(nullif(btrim(coalesce(new.raw_user_meta_data->>'full_name', '')), ''), ''),
        -- Public signup may self-declare individual/business/community.
        -- Admin accounts are provisioned by an admin afterwards.
        case
            when new.raw_user_meta_data->>'role' = 'business' then 'business'
            when new.raw_user_meta_data->>'role' = 'community' then 'community'
            else 'individual'
        end,
        nullif(new.raw_user_meta_data->>'phone', ''),
        nullif(new.raw_user_meta_data->>'locality_id', '')::uuid
    );
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

create or replace function public.sync_profile_email()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if new.email is distinct from old.email then
        update public.profiles set email = new.email where id = new.id;
    end if;
    if nullif(btrim(coalesce(new.raw_user_meta_data->>'full_name', '')), '') is not null
       and new.raw_user_meta_data->>'full_name' is distinct from old.raw_user_meta_data->>'full_name' then
        update public.profiles set full_name = new.raw_user_meta_data->>'full_name' where id = new.id;
    end if;
    return new;
end;
$$;

drop trigger if exists on_auth_user_updated on auth.users;
create trigger on_auth_user_updated
    after update on auth.users
    for each row execute function public.sync_profile_email();

-- ---------------------------------------------------------------------------
-- profile protection — role / verification flags are admin-only
-- ---------------------------------------------------------------------------
create or replace function public.protect_profile_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if (new.role is distinct from old.role
        or new.phone_verified is distinct from old.phone_verified
        or new.govt_id_verified is distinct from old.govt_id_verified
        or new.email is distinct from old.email
        or new.created_at is distinct from old.created_at)
       and not public.is_admin()
       and not public.is_service_role() then
        raise exception 'only admins may change role, verification flags, email, or join date' using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists protect_profile_fields on public.profiles;
create trigger protect_profile_fields
    before update on public.profiles
    for each row execute function public.protect_profile_fields();

-- ---------------------------------------------------------------------------
-- feed confirms — maintain confirm_count atomically
-- ---------------------------------------------------------------------------
create or replace function public.bump_feed_confirm_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    update public.feed_posts set confirm_count = confirm_count + 1 where id = new.post_id;
    return new;
end;
$$;

drop trigger if exists bump_feed_confirm_count on public.feed_post_confirms;
create trigger bump_feed_confirm_count
    after insert on public.feed_post_confirms
    for each row execute function public.bump_feed_confirm_count();

-- ---------------------------------------------------------------------------
-- request replies — only on open, unexpired requests
-- ---------------------------------------------------------------------------
create or replace function public.guard_request_reply()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_status   text;
    v_needed_by timestamptz;
begin
    select status, needed_by into v_status, v_needed_by
    from public.requests where id = new.request_id;
    if not found then
        raise exception 'request not found' using errcode = '42501';
    end if;
    if v_status <> 'open' or v_needed_by < now() then
        raise exception 'this request is closed' using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists guard_request_reply on public.request_replies;
create trigger guard_request_reply
    before insert on public.request_replies
    for each row execute function public.guard_request_reply();

-- ---------------------------------------------------------------------------
-- conversations — normalize the pair (user_a < user_b), block self-chat
-- ---------------------------------------------------------------------------
create or replace function public.normalize_conversation_pair()
returns trigger
language plpgsql
as $$
declare
    tmp uuid;
begin
    if new.user_a_id = new.user_b_id then
        raise exception 'cannot start a conversation with yourself' using errcode = '42501';
    end if;
    if new.user_a_id > new.user_b_id then
        tmp := new.user_a_id;
        new.user_a_id := new.user_b_id;
        new.user_b_id := tmp;
    end if;
    return new;
end;
$$;

drop trigger if exists normalize_conversation_pair on public.conversations;
create trigger normalize_conversation_pair
    before insert on public.conversations
    for each row execute function public.normalize_conversation_pair();

-- ---------------------------------------------------------------------------
-- messages — keep the conversation's last_message_at fresh
-- ---------------------------------------------------------------------------
create or replace function public.touch_conversation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    update public.conversations set last_message_at = new.created_at where id = new.conversation_id;
    return new;
end;
$$;

drop trigger if exists touch_conversation on public.messages;
create trigger touch_conversation
    after insert on public.messages
    for each row execute function public.touch_conversation();

-- ---------------------------------------------------------------------------
-- reviews — recompute community-driven verification ("Verified by N neighbours")
-- ---------------------------------------------------------------------------
create or replace function public.recompute_provider_verification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_provider uuid := coalesce(new.provider_id, old.provider_id);
    v_count    integer;
begin
    select count(*) into v_count
    from public.reviews
    where provider_id = v_provider and btrim(text) <> '';
    update public.provider_profiles
       set verification_count = v_count,
           verified = (v_count >= 3)
     where id = v_provider;
    return coalesce(new, old);
end;
$$;

drop trigger if exists recompute_provider_verification_insert on public.reviews;
create trigger recompute_provider_verification_insert
    after insert on public.reviews
    for each row execute function public.recompute_provider_verification();

drop trigger if exists recompute_provider_verification_delete on public.reviews;
create trigger recompute_provider_verification_delete
    after delete on public.reviews
    for each row execute function public.recompute_provider_verification();

-- ===========================================================================
-- RPC: feed
-- ===========================================================================

create or replace function public.feed_list(
    p_lat double precision,
    p_lng double precision,
    p_radius_km double precision default 3,
    p_category text default null,
    p_q text default null,
    p_include_resolved boolean default false
)
returns table (
    id uuid, user_id uuid, author_name text, author_role text, category text,
    text text, distance_m double precision, created_at timestamptz,
    expires_at timestamptz, confirm_count integer, confirmed_by_me boolean,
    resolved boolean, urgent boolean
)
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me     uuid := auth.uid();
    v_center geography := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return query
        select fp.id, fp.user_id, pr.full_name, pr.role, fp.category, fp.text,
               round(ST_Distance(fp.location, v_center))::double precision,
               fp.created_at, fp.expires_at, fp.confirm_count,
               exists (
                   select 1 from public.feed_post_confirms c
                   where c.post_id = fp.id and c.user_id = v_me
               ),
               fp.resolved, fp.urgent
        from public.feed_posts fp
        join public.profiles pr on pr.id = fp.user_id
        where ST_DWithin(fp.location, v_center, p_radius_km * 1000)
          and fp.expires_at > now()
          and (p_category is null or fp.category = p_category)
          and (p_q is null or fp.text ilike '%' || p_q || '%')
          and (p_include_resolved or not fp.resolved)
        order by fp.created_at desc, ST_Distance(fp.location, v_center) asc;
end;
$$;

create or replace function public.post_get(p_post_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_row jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select jsonb_build_object(
        'id', fp.id, 'user_id', fp.user_id, 'author_name', pr.full_name,
        'author_role', pr.role, 'category', fp.category, 'text', fp.text,
        'distance_m', null, 'created_at', fp.created_at, 'expires_at', fp.expires_at,
        'confirm_count', fp.confirm_count,
        'confirmed_by_me', exists (
            select 1 from public.feed_post_confirms c
            where c.post_id = fp.id and c.user_id = v_me
        ),
        'resolved', fp.resolved, 'urgent', fp.urgent
    )
    into v_row
    from public.feed_posts fp
    join public.profiles pr on pr.id = fp.user_id
    where fp.id = p_post_id;

    if v_row is null then
        raise exception 'post not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

-- ===========================================================================
-- RPC: directory (providers + reviews)
-- ===========================================================================

create or replace function public.providers_list(
    p_lat double precision,
    p_lng double precision,
    p_radius_km double precision default 10,
    p_category text default null,
    p_verified_only boolean default false,
    p_q text default null
)
returns table (
    id uuid, user_id uuid, display_name text, category text, tagline text,
    price_range text, availability text, service_area_km double precision,
    verified boolean, verification_count integer, review_count bigint,
    avg_rating double precision, distance_m double precision
)
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me     uuid := auth.uid();
    v_center geography := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return query
        select pp.id, pp.user_id, pr.full_name, pp.category, pp.tagline,
               pp.price_range, pp.availability, pp.service_area_km,
               pp.verified, pp.verification_count,
               coalesce(agg.review_count, 0)::bigint,
               round(coalesce(agg.avg_rating, 0)::numeric, 1)::double precision,
               round(ST_Distance(pp.location, v_center))::double precision
        from public.provider_profiles pp
        join public.profiles pr on pr.id = pp.user_id
        left join lateral (
            select count(*) as review_count, avg(rating) as avg_rating
            from public.reviews r
            where r.provider_id = pp.id
        ) agg on true
        where ST_DWithin(pp.location, v_center, p_radius_km * 1000)
          and (p_category is null or pp.category = p_category)
          and (not p_verified_only or pp.verified)
          and (p_q is null
               or pp.tagline ilike '%' || p_q || '%'
               or pr.full_name ilike '%' || p_q || '%')
        order by pp.verified desc, ST_Distance(pp.location, v_center) asc;
end;
$$;

create or replace function public.provider_get(p_provider_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_row jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select jsonb_build_object(
        'id', pp.id, 'user_id', pp.user_id, 'display_name', pr.full_name,
        'category', pp.category, 'tagline', pp.tagline, 'price_range', pp.price_range,
        'availability', pp.availability, 'service_area_km', pp.service_area_km,
        'verified', pp.verified, 'verification_count', pp.verification_count,
        'review_count', coalesce(agg.review_count, 0),
        'avg_rating', round(coalesce(agg.avg_rating, 0)::numeric, 1),
        'distance_m', null,
        'reviews', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', rv.id, 'provider_id', rv.provider_id, 'reviewer_id', rv.reviewer_id,
                'reviewer_name', reviewer.full_name, 'rating', rv.rating,
                'text', rv.text, 'created_at', rv.created_at
            ) order by rv.created_at desc)
            from public.reviews rv
            join public.profiles reviewer on reviewer.id = rv.reviewer_id
            where rv.provider_id = pp.id
        ), '[]'::jsonb)
    )
    into v_row
    from public.provider_profiles pp
    join public.profiles pr on pr.id = pp.user_id
    left join lateral (
        select count(*) as review_count, avg(rating) as avg_rating
        from public.reviews r
        where r.provider_id = pp.id
    ) agg on true
    where pp.id = p_provider_id;

    if v_row is null then
        raise exception 'provider not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

-- ===========================================================================
-- RPC: requests + replies
-- ===========================================================================

create or replace function public.requests_list(
    p_lat double precision,
    p_lng double precision,
    p_radius_km double precision default 3,
    p_type text default null,
    p_status text default 'open',
    p_q text default null
)
returns table (
    id uuid, user_id uuid, author_name text, type text, text text,
    distance_m double precision, needed_by timestamptz, status text,
    reply_count bigint, created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me     uuid := auth.uid();
    v_center geography := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return query
        select rq.id, rq.user_id, pr.full_name, rq.type, rq.text,
               round(ST_Distance(rq.location, v_center))::double precision,
               rq.needed_by, rq.status, coalesce(rc.cnt, 0)::bigint, rq.created_at
        from public.requests rq
        join public.profiles pr on pr.id = rq.user_id
        left join (
            select request_id, count(*) as cnt
            from public.request_replies group by request_id
        ) rc on rc.request_id = rq.id
        where ST_DWithin(rq.location, v_center, p_radius_km * 1000)
          and (p_type is null or rq.type = p_type)
          and (p_q is null or rq.text ilike '%' || p_q || '%')
          and case
                when p_status = 'open' then rq.status = 'open' and rq.needed_by > now()
                else rq.status = p_status
              end
        order by rq.needed_by asc, ST_Distance(rq.location, v_center) asc;
end;
$$;

create or replace function public.request_get(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_row jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select jsonb_build_object(
        'id', rq.id, 'user_id', rq.user_id, 'author_name', pr.full_name,
        'type', rq.type, 'text', rq.text, 'distance_m', null,
        'needed_by', rq.needed_by, 'status', rq.status,
        'reply_count', coalesce(rc.cnt, 0), 'created_at', rq.created_at,
        'replies', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', rr.id, 'request_id', rr.request_id, 'user_id', rr.user_id,
                'author_name', author.full_name, 'message', rr.message,
                'created_at', rr.created_at
            ) order by rr.created_at asc)
            from public.request_replies rr
            join public.profiles author on author.id = rr.user_id
            where rr.request_id = rq.id
        ), '[]'::jsonb)
    )
    into v_row
    from public.requests rq
    join public.profiles pr on pr.id = rq.user_id
    left join (
        select request_id, count(*) as cnt
        from public.request_replies group by request_id
    ) rc on rc.request_id = rq.id
    where rq.id = p_request_id;

    if v_row is null then
        raise exception 'request not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

-- ===========================================================================
-- RPC: map markers — one call, three kinds
-- ===========================================================================

create or replace function public.map_markers(
    p_lat double precision,
    p_lng double precision,
    p_radius_km double precision default 5
)
returns table (
    id uuid, kind text, category text, title text, lat double precision,
    lng double precision, distance_m double precision, meta text, href text
)
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me     uuid := auth.uid();
    v_center geography := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return query
        (select fp.id, 'post'::text, fp.category, fp.text,
               ST_Y(fp.location::geometry), ST_X(fp.location::geometry),
               round(ST_Distance(fp.location, v_center))::double precision,
               'expires ' || to_char(fp.expires_at, 'HH24:MI')::text,
               '/posts/' || fp.id::text
        from public.feed_posts fp
        where ST_DWithin(fp.location, v_center, p_radius_km * 1000)
          and fp.expires_at > now() and not fp.resolved
        order by fp.created_at desc
        limit 100)
    union all
        (select rq.id, 'request'::text, rq.type, rq.text,
               ST_Y(rq.location::geometry), ST_X(rq.location::geometry),
               round(ST_Distance(rq.location, v_center))::double precision,
               'needed by ' || to_char(rq.needed_by, 'DD Mon HH24:MI')::text,
               '/requests/' || rq.id::text
        from public.requests rq
        where ST_DWithin(rq.location, v_center, p_radius_km * 1000)
          and rq.status = 'open' and rq.needed_by > now()
        order by rq.needed_by asc
        limit 100)
    union all
        (select pp.id, 'provider'::text, pp.category, pp.tagline,
               ST_Y(pp.location::geometry), ST_X(pp.location::geometry),
               round(ST_Distance(pp.location, v_center))::double precision,
               case when pp.verified
                    then 'Verified by ' || pp.verification_count::text
                    else coalesce(agg.review_count, 0)::text || ' review(s)'
               end,
               '/providers/' || pp.id::text
        from public.provider_profiles pp
        left join lateral (
            select count(*) as review_count from public.reviews r where r.provider_id = pp.id
        ) agg on true
        where ST_DWithin(pp.location, v_center, p_radius_km * 1000)
        order by ST_Distance(pp.location, v_center) asc
        limit 100);
end;
$$;

-- ===========================================================================
-- RPC: profile activity + notifications (derived, like the old backend)
-- ===========================================================================

create or replace function public.my_activity()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me   uuid := auth.uid();
    v_items jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;

    select coalesce(jsonb_agg(x), '[]'::jsonb) into v_items
    from (
        -- Each branch is parenthesized: PostgreSQL requires parens around a
        -- UNION operand that carries its own ORDER BY / LIMIT.
        (select jsonb_build_object(
            'type', 'post', 'title', fp.category, 'detail', left(fp.text, 160),
            'created_at', fp.created_at
        ) as x
        from public.feed_posts fp
        where fp.user_id = v_me
        order by fp.created_at desc limit 10)
        union all
        (select jsonb_build_object(
            'type', 'request', 'title', rq.type, 'detail', left(rq.text, 160),
            'created_at', rq.created_at
        )
        from public.requests rq
        where rq.user_id = v_me
        order by rq.created_at desc limit 10)
        union all
        (select jsonb_build_object(
            'type', 'review', 'title', 'Reviewed ' || pr.full_name,
            'detail', left(rv.text, 160), 'created_at', rv.created_at
        )
        from public.reviews rv
        join public.provider_profiles pp on pp.id = rv.provider_id
        join public.profiles pr on pr.id = pp.user_id
        where rv.reviewer_id = v_me
        order by rv.created_at desc limit 10)
        union all
        (select jsonb_build_object(
            'type', 'reply', 'title', 'Replied to a request',
            'detail', left(rr.message, 160), 'created_at', rr.created_at
        )
        from public.request_replies rr
        where rr.user_id = v_me
        order by rr.created_at desc limit 10)
    ) t;

    return jsonb_build_object(
        'posts_count',    (select count(*) from public.feed_posts where user_id = v_me),
        'requests_count', (select count(*) from public.requests where user_id = v_me),
        'reviews_count',  (select count(*) from public.reviews where reviewer_id = v_me),
        'replies_count',  (select count(*) from public.request_replies where user_id = v_me),
        'items', coalesce((
            select jsonb_agg(y)
            from (
                select y
                from jsonb_array_elements(v_items) y
                order by (y->>'created_at')::timestamptz desc
                limit 12
            ) s
        ), '[]'::jsonb)
    );
end;
$$;

create or replace function public.my_notifications()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me   uuid := auth.uid();
    v_items jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;

    select coalesce(jsonb_agg(x), '[]'::jsonb) into v_items
    from (
        -- Each branch is parenthesized: PostgreSQL requires parens around a
        -- UNION operand that carries its own ORDER BY / LIMIT.
        -- replies to my requests
        (select jsonb_build_object(
            'id', 'reply:' || rr.id::text, 'type', 'reply',
            'title', replier.full_name || ' replied to your request',
            'detail', left(rr.message, 160), 'created_at', rr.created_at,
            'target_type', 'request', 'target_id', rq.id
        ) as x
        from public.request_replies rr
        join public.requests rq on rq.id = rr.request_id
        join public.profiles replier on replier.id = rr.user_id
        where rq.user_id = v_me and rr.user_id <> v_me
        order by rr.created_at desc limit 10)
        union all
        -- confirms on my posts
        (select jsonb_build_object(
            'id', 'confirm:' || c.id::text, 'type', 'confirm',
            'title', 'A neighbor confirmed your post',
            'detail', left(fp.text, 160), 'created_at', c.created_at,
            'target_type', 'post', 'target_id', fp.id
        )
        from public.feed_post_confirms c
        join public.feed_posts fp on fp.id = c.post_id
        where fp.user_id = v_me and c.user_id <> v_me
        order by c.created_at desc limit 10)
        union all
        -- reviews on my provider profile
        (select jsonb_build_object(
            'id', 'review:' || rv.id::text, 'type', 'review',
            'title', reviewer.full_name || ' reviewed your service',
            'detail', left(rv.text, 160), 'created_at', rv.created_at,
            'target_type', 'provider', 'target_id', rv.provider_id
        )
        from public.reviews rv
        join public.provider_profiles pp on pp.id = rv.provider_id
        join public.profiles reviewer on reviewer.id = rv.reviewer_id
        where pp.user_id = v_me
        order by rv.created_at desc limit 10)
    ) t;

    return coalesce((
        select jsonb_agg(y)
        from (
            select y
            from jsonb_array_elements(v_items) y
            order by (y->>'created_at')::timestamptz desc
            limit 20
        ) s
    ), '[]'::jsonb);
end;
$$;

-- ===========================================================================
-- RPC: direct messages
-- ===========================================================================

create or replace function public.start_conversation(p_other_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me          uuid := auth.uid();
    v_conv_id     uuid;
    v_other_name  text;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if p_other_user_id = v_me then
        raise exception 'cannot message yourself' using errcode = '42501';
    end if;
    select full_name into v_other_name
    from public.profiles where id = p_other_user_id;
    if not found then
        raise exception 'user not found' using errcode = '42501';
    end if;

    select id into v_conv_id
    from public.conversations
    where user_a_id = least(v_me, p_other_user_id)
      and user_b_id = greatest(v_me, p_other_user_id);

    if v_conv_id is null then
        insert into public.conversations (user_a_id, user_b_id)
        values (least(v_me, p_other_user_id), greatest(v_me, p_other_user_id))
        returning id into v_conv_id;
    end if;

    return jsonb_build_object(
        'id', v_conv_id,
        'other_user_id', p_other_user_id,
        'other_name', v_other_name,
        'messages', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', m.id, 'conversation_id', m.conversation_id,
                'sender_id', m.sender_id, 'sender_name', s.full_name,
                'body', m.body, 'created_at', m.created_at, 'read_at', m.read_at
            ) order by m.created_at asc)
            from public.messages m
            join public.profiles s on s.id = m.sender_id
            where m.conversation_id = v_conv_id
        ), '[]'::jsonb)
    );
end;
$$;

create or replace function public.list_conversations()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(row order by (row->>'last_message_at')::timestamptz desc)
        from (
            select jsonb_build_object(
                'id', c.id,
                'other_user_id', other.id,
                'other_name', other.full_name,
                'last_message', coalesce(last.body, ''),
                'last_message_at', c.last_message_at,
                'unread_count', coalesce(unread.cnt, 0)
            ) as row
            from public.conversations c
            join public.profiles other
              on other.id = case when c.user_a_id = v_me then c.user_b_id else c.user_a_id end
            left join lateral (
                select body from public.messages m
                where m.conversation_id = c.id
                order by m.created_at desc limit 1
            ) last on true
            left join lateral (
                select count(*) as cnt from public.messages m2
                where m2.conversation_id = c.id
                  and m2.sender_id <> v_me and m2.read_at is null
            ) unread on true
            where c.user_a_id = v_me or c.user_b_id = v_me
        ) t
    ), '[]'::jsonb);
end;
$$;

create or replace function public.get_conversation(p_conversation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_conv public.conversations%rowtype;
    v_other_name text;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select * into v_conv
    from public.conversations
    where id = p_conversation_id
      and (user_a_id = v_me or user_b_id = v_me);
    if not found then
        raise exception 'conversation not found' using errcode = '42501';
    end if;

    -- Opening the thread marks the other person's messages as read.
    update public.messages
       set read_at = now()
     where conversation_id = p_conversation_id
       and sender_id <> v_me and read_at is null;

    select full_name into v_other_name
    from public.profiles
    where id = case when v_conv.user_a_id = v_me then v_conv.user_b_id else v_conv.user_a_id end;

    return jsonb_build_object(
        'id', v_conv.id,
        'other_user_id', case when v_conv.user_a_id = v_me then v_conv.user_b_id else v_conv.user_a_id end,
        'other_name', v_other_name,
        'messages', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', m.id, 'conversation_id', m.conversation_id,
                'sender_id', m.sender_id, 'sender_name', s.full_name,
                'body', m.body, 'created_at', m.created_at, 'read_at', m.read_at
            ) order by m.created_at asc)
            from public.messages m
            join public.profiles s on s.id = m.sender_id
            where m.conversation_id = p_conversation_id
        ), '[]'::jsonb)
    );
end;
$$;

-- ===========================================================================
-- RPC: bookings
-- ===========================================================================

create or replace function public.my_bookings()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(row order by (row->>'created_at')::timestamptz desc)
        from (
            select jsonb_build_object(
                'id', b.id, 'provider_id', pp.id,
                'provider_name', owner.full_name,
                'provider_category', pp.category,
                'customer_id', b.customer_id,
                'customer_name', customer.full_name,
                'message', b.message, 'status', b.status, 'reply', b.reply,
                'direction', case when pp.user_id = v_me then 'incoming' else 'outgoing' end,
                'created_at', b.created_at
            ) as row
            from public.booking_requests b
            join public.provider_profiles pp on pp.id = b.provider_id
            join public.profiles owner on owner.id = pp.user_id
            join public.profiles customer on customer.id = b.customer_id
            where pp.user_id = v_me or b.customer_id = v_me
        ) t
    ), '[]'::jsonb);
end;
$$;

create or replace function public.respond_booking(
    p_booking_id uuid,
    p_status text,
    p_reply text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me           uuid := auth.uid();
    v_provider_id  uuid;
    v_customer_id  uuid;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if p_status not in ('accepted', 'declined') then
        raise exception 'invalid status';
    end if;

    select provider_id, customer_id into v_provider_id, v_customer_id
    from public.booking_requests where id = p_booking_id;
    if not found then
        raise exception 'booking not found' using errcode = '42501';
    end if;
    if not exists (
        select 1 from public.provider_profiles
        where id = v_provider_id and user_id = v_me
    ) then
        raise exception 'only the provider can respond' using errcode = '42501';
    end if;

    update public.booking_requests
       set status = p_status,
           reply = nullif(btrim(coalesce(p_reply, '')), '')
     where id = p_booking_id;

    -- Accepting opens a 1:1 conversation so the two neighbours can coordinate.
    if p_status = 'accepted' then
        insert into public.conversations (user_a_id, user_b_id)
        values (least(v_me, v_customer_id), greatest(v_me, v_customer_id))
        on conflict (user_a_id, user_b_id) do nothing;
    end if;

    return jsonb_build_object('ok', true);
end;
$$;

-- ===========================================================================
-- RPC: admin (platform super-admin)
-- ===========================================================================

create or replace function public.admin_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_counts  jsonb;
    v_cat     jsonb;
    v_signups jsonb;
    v_reports jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;

    select jsonb_build_object(
        'users',             (select count(*) from public.profiles),
        'businesses',        (select count(*) from public.profiles where role = 'business'),
        'communities',       (select count(*) from public.profiles where role = 'community'),
        'feed_posts',        (select count(*) from public.feed_posts),
        'active_posts',      (select count(*) from public.feed_posts where expires_at > now() and not resolved),
        'open_requests',     (select count(*) from public.requests where status = 'open'),
        'providers',         (select count(*) from public.provider_profiles),
        'verified_providers',(select count(*) from public.provider_profiles where verified),
        'reviews',           (select count(*) from public.reviews),
        'reports',           (select count(*) from public.reports)
    ) into v_counts;

    select coalesce(jsonb_agg(jsonb_build_object('category', fp.category, 'count', cnt)), '[]'::jsonb)
    into v_cat
    from (
        select category, count(*) as cnt from public.feed_posts group by category
    ) fp;

    select coalesce(jsonb_agg(jsonb_build_object('date', to_char(d, 'YYYY-MM-DD'), 'count', coalesce(c.cnt, 0)) order by d), '[]'::jsonb)
    into v_signups
    from generate_series(current_date - 6, current_date, interval '1 day') as d
    left join (
        select created_at::date as day, count(*) as cnt
        from public.profiles group by created_at::date
    ) c on c.day = d::date;

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', r.id, 'reporter_name', r.reporter_name, 'target_type', r.target_type,
        'target_id', r.target_id, 'reason', r.reason, 'created_at', r.created_at
    ) order by r.created_at desc), '[]'::jsonb)
    into v_reports
    from (
        select r.id, r.target_type, r.target_id, r.reason, r.created_at, pr.full_name as reporter_name
        from public.reports r
        join public.profiles pr on pr.id = r.reporter_id
        order by r.created_at desc
        limit 10
    ) r;

    return jsonb_build_object(
        'counts', v_counts,
        'posts_by_category', v_cat,
        'signups_last_7_days', v_signups,
        'recent_reports', v_reports
    );
end;
$$;

create or replace function public.admin_users(
    p_q text default null,
    p_role text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'email', s.email, 'full_name', s.full_name,
            'role', s.role, 'phone', s.phone,
            'phone_verified', s.phone_verified,
            'govt_id_verified', s.govt_id_verified,
            'locality_name', s.locality_name, 'created_at', s.created_at
        ) order by s.created_at desc)
        from (
            select pr.id, pr.email, pr.full_name, pr.role, pr.phone,
                   pr.phone_verified, pr.govt_id_verified,
                   lo.name as locality_name, pr.created_at
            from public.profiles pr
            left join public.localities lo on lo.id = pr.locality_id
            where (p_q is null or pr.email ilike '%' || p_q || '%' or pr.full_name ilike '%' || p_q || '%')
              and (p_role is null or pr.role = p_role)
            order by pr.created_at desc
            limit 200
        ) s
    ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_update_user(
    p_user_id uuid,
    p_role text default null,
    p_phone_verified boolean default null,
    p_govt_id_verified boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    if p_role is not null and p_role not in ('individual', 'business', 'community', 'admin') then
        raise exception 'invalid role';
    end if;
    -- An admin cannot demote themselves: the role is a privileged database
    -- flag, not a user-facing category, and accidental self-demotion would
    -- lock the platform out of its own console.
    if p_role is not null and p_role <> 'admin' and p_user_id = auth.uid() then
        raise exception 'administrators cannot remove their own admin role' using errcode = '42501';
    end if;

    update public.profiles
       set role = coalesce(p_role, role),
           phone_verified = coalesce(p_phone_verified, phone_verified),
           govt_id_verified = coalesce(p_govt_id_verified, govt_id_verified)
     where id = p_user_id
     returning jsonb_build_object(
        'id', id, 'email', email, 'full_name', full_name, 'role', role,
        'phone', phone, 'phone_verified', phone_verified,
        'govt_id_verified', govt_id_verified, 'created_at', created_at
     ) into v_row;

    if v_row is null then
        raise exception 'user not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

create or replace function public.admin_posts()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'author_name', s.author_name, 'author_role', s.author_role,
            'category', s.category, 'text', s.text,
            'confirm_count', s.confirm_count, 'resolved', s.resolved,
            'urgent', s.urgent, 'created_at', s.created_at, 'expires_at', s.expires_at
        ) order by s.created_at desc)
        from (
            select fp.id, pr.full_name as author_name, pr.role as author_role,
                   fp.category, fp.text, fp.confirm_count, fp.resolved,
                   fp.urgent, fp.created_at, fp.expires_at
            from public.feed_posts fp
            join public.profiles pr on pr.id = fp.user_id
            order by fp.created_at desc
            limit 100
        ) s
    ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_resolve_post(p_post_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    update public.feed_posts
       set resolved = true, resolved_at = now()
     where id = p_post_id
     returning jsonb_build_object('ok', true, 'id', id) into v_row;
    if v_row is null then
        raise exception 'post not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

create or replace function public.admin_delete_post(p_post_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    delete from public.feed_posts where id = p_post_id returning jsonb_build_object('ok', true) into v_row;
    if v_row is null then
        raise exception 'post not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

create or replace function public.admin_requests()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'author_name', s.author_name, 'type', s.type,
            'text', s.text, 'status', s.status,
            'reply_count', s.reply_count, 'needed_by', s.needed_by,
            'created_at', s.created_at
        ) order by s.created_at desc)
        from (
            select rq.id, pr.full_name as author_name, rq.type, rq.text,
                   rq.status, coalesce(rc.cnt, 0) as reply_count,
                   rq.needed_by, rq.created_at
            from public.requests rq
            join public.profiles pr on pr.id = rq.user_id
            left join (
                select request_id, count(*) as cnt from public.request_replies group by request_id
            ) rc on rc.request_id = rq.id
            order by rq.created_at desc
            limit 100
        ) s
    ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_delete_request(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    delete from public.requests where id = p_request_id returning jsonb_build_object('ok', true) into v_row;
    if v_row is null then
        raise exception 'request not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

create or replace function public.admin_providers()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'display_name', s.display_name, 'category', s.category,
            'tagline', s.tagline, 'verified', s.verified,
            'verification_count', s.verification_count,
            'review_count', s.review_count,
            'avg_rating', s.avg_rating,
            'created_at', s.created_at
        ) order by s.created_at desc)
        from (
            select pp.id, pr.full_name as display_name, pp.category,
                   pp.tagline, pp.verified, pp.verification_count,
                   coalesce(agg.review_count, 0) as review_count,
                   round(coalesce(agg.avg_rating, 0)::numeric, 1) as avg_rating,
                   pp.created_at
            from public.provider_profiles pp
            join public.profiles pr on pr.id = pp.user_id
            left join lateral (
                select count(*) as review_count, avg(rating) as avg_rating
                from public.reviews r where r.provider_id = pp.id
            ) agg on true
            order by pp.created_at desc
            limit 100
        ) s
    ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_delete_provider(p_provider_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    delete from public.provider_profiles where id = p_provider_id returning jsonb_build_object('ok', true) into v_row;
    if v_row is null then
        raise exception 'provider not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

create or replace function public.admin_reports()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', s.id, 'reporter_name', s.reporter_name, 'target_type', s.target_type,
            'target_id', s.target_id, 'reason', s.reason, 'created_at', s.created_at
        ) order by s.created_at desc)
        from (
            select r.id, pr.full_name as reporter_name, r.target_type,
                   r.target_id, r.reason, r.created_at
            from public.reports r
            join public.profiles pr on pr.id = r.reporter_id
            order by r.created_at desc
            limit 100
        ) s
    ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_dismiss_report(p_report_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row jsonb;
begin
    if not public.is_admin() then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    delete from public.reports where id = p_report_id returning jsonb_build_object('ok', true) into v_row;
    if v_row is null then
        raise exception 'report not found' using errcode = '42501';
    end if;
    return v_row;
end;
$$;

-- ===========================================================================
-- RPC: community (RWA / society) dashboard — locality-scoped
-- ===========================================================================

create or replace function public.community_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me           uuid := auth.uid();
    v_role         text;
    v_locality_id  uuid;
    v_locality     public.localities%rowtype;
    v_center       geography;
    v_radius_m     double precision := 5000;
    v_posts        jsonb;
    v_cat          jsonb;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select role, locality_id into v_role, v_locality_id
    from public.profiles where id = v_me;
    if v_role not in ('community', 'admin') then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    if v_locality_id is null then
        raise exception 'no locality assigned';
    end if;
    select * into v_locality from public.localities where id = v_locality_id;
    if not found then
        raise exception 'locality not found';
    end if;
    v_center := ST_SetSRID(ST_MakePoint(v_locality.lng, v_locality.lat), 4326)::geography;

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', s.id, 'author_name', s.author_name, 'author_role', s.author_role,
        'category', s.category, 'text', s.text, 'confirm_count', s.confirm_count,
        'resolved', s.resolved, 'urgent', s.urgent,
        'created_at', s.created_at, 'expires_at', s.expires_at
    ) order by s.created_at desc), '[]'::jsonb)
    into v_posts
    from (
        select fp.id, pr.full_name as author_name, pr.role as author_role,
               fp.category, fp.text, fp.confirm_count, fp.resolved,
               fp.urgent, fp.created_at, fp.expires_at
        from public.feed_posts fp
        join public.profiles pr on pr.id = fp.user_id
        where ST_DWithin(fp.location, v_center, v_radius_m)
        order by fp.created_at desc
        limit 20
    ) s;

    select coalesce(jsonb_agg(jsonb_build_object('category', fp.category, 'count', cnt)), '[]'::jsonb)
    into v_cat
    from (
        select fp.category, count(*) as cnt
        from public.feed_posts fp
        where ST_DWithin(fp.location, v_center, v_radius_m)
        group by fp.category
    ) fp;

    return jsonb_build_object(
        'locality_name', v_locality.name,
        'post_count', (select count(*) from public.feed_posts where ST_DWithin(location, v_center, v_radius_m)),
        'active_post_count', (select count(*) from public.feed_posts where ST_DWithin(location, v_center, v_radius_m) and expires_at > now() and not resolved),
        'request_count', (select count(*) from public.requests where ST_DWithin(location, v_center, v_radius_m) and status = 'open'),
        'provider_count', (select count(*) from public.provider_profiles where ST_DWithin(location, v_center, v_radius_m)),
        'posts_by_category', v_cat,
        'recent_posts', v_posts
    );
end;
$$;

create or replace function public.community_moderate_post(p_post_id uuid, p_action text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me           uuid := auth.uid();
    v_role         text;
    v_locality_id  uuid;
    v_locality     public.localities%rowtype;
    v_center       geography;
    v_radius_m     double precision := 5000;
    v_post_location geography;
begin
    if v_me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    select role, locality_id into v_role, v_locality_id
    from public.profiles where id = v_me;
    if v_role not in ('community', 'admin') then
        raise exception 'forbidden' using errcode = '42501';
    end if;
    if v_locality_id is null then
        raise exception 'no locality assigned';
    end if;
    select * into v_locality from public.localities where id = v_locality_id;
    if not found then
        raise exception 'locality not found';
    end if;
    v_center := ST_SetSRID(ST_MakePoint(v_locality.lng, v_locality.lat), 4326)::geography;

    select location into v_post_location from public.feed_posts where id = p_post_id;
    if not found then
        raise exception 'post not found' using errcode = '42501';
    end if;
    if not ST_DWithin(v_post_location, v_center, v_radius_m) then
        raise exception 'this post is outside your society''s area' using errcode = '42501';
    end if;

    if p_action = 'resolve' then
        update public.feed_posts set resolved = true, resolved_at = now() where id = p_post_id;
    elsif p_action = 'delete' then
        delete from public.feed_posts where id = p_post_id;
    else
        raise exception 'invalid action';
    end if;
    return jsonb_build_object('ok', true);
end;
$$;
