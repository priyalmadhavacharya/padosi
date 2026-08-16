-- ============================================================================
-- LocalPulse → Supabase · Migration 0007 — community signup + auth hardening
--
-- This file is the DELTA for projects that already ran 0001–0006. Every
-- statement is idempotent (create or replace / drop policy if exists), so it
-- can also be run on a fresh setup without harm.
--
-- What it changes (and why):
--
--   1. Community (RWA/society) self-signup. The public signup flow now offers
--      Individual / Business / Community. `handle_new_user` maps the
--      `community` self-declaration to the real `community` role, and the
--      profiles INSERT policy accepts it. `admin` is still NOT selectable by
--      the public — admins are provisioned by an existing admin or the seed.
--
--   2. Service-role GUC fix. The guard triggers (protect_profile_fields and
--      the 0006 integrity guards) previously checked `request.jwt.role`,
--      which Supabase/GoTrue never sets — the role claim arrives as
--      `request.jwt.claim.role`. That meant the service-role exemption never
--      fired and the dev seed (and any server-side tooling) could not change
--      roles. `is_service_role()` reads the GUC the way Supabase actually
--      sets it, and every guard now uses it.
--
--   3. Admin role immutability. `admin_update_user` refuses to let an admin
--      demote their own account. Admin is a privileged database role, never
--      a user-facing category: a "category" change can never downgrade an
--      admin. Other admins can still manage each other's roles.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 2) service-role detection helper (used by all guard triggers)
-- ---------------------------------------------------------------------------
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
-- 1) community self-signup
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

drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles
    for insert to authenticated
    with check (id = auth.uid() and role in ('individual', 'business', 'community'));

-- ---------------------------------------------------------------------------
-- 2) corrected guard triggers (service-role GUC)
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

create or replace function public.guard_provider_profile_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if (new.verified is distinct from old.verified
        or new.verification_count is distinct from old.verification_count
        or new.user_id is distinct from old.user_id
        or new.created_at is distinct from old.created_at
        or new.id is distinct from old.id)
       and not public.is_admin()
       and not public.is_service_role() then
        raise exception 'only admins may change verification, ownership, or join date' using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists guard_provider_profile_update on public.provider_profiles;
create trigger guard_provider_profile_update
    before update on public.provider_profiles
    for each row execute function public.guard_provider_profile_update();

create or replace function public.guard_feed_post_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if (new.user_id is distinct from old.user_id
        or new.created_at is distinct from old.created_at
        or new.confirm_count is distinct from old.confirm_count
        or new.id is distinct from old.id)
       and not public.is_admin()
       and not public.is_service_role() then
        raise exception 'only admins may change this post''s metadata' using errcode = '42501';
    end if;
    if new.expires_at > now() + interval '48 hours'
       and not public.is_admin()
       and not public.is_service_role() then
        raise exception 'a post cannot live longer than 48 hours' using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists guard_feed_post_update on public.feed_posts;
create trigger guard_feed_post_update
    before update on public.feed_posts
    for each row execute function public.guard_feed_post_update();

create or replace function public.guard_request_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if (new.user_id is distinct from old.user_id
        or new.created_at is distinct from old.created_at
        or new.id is distinct from old.id)
       and not public.is_admin()
       and not public.is_service_role() then
        raise exception 'only admins may change this request''s owner or date' using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists guard_request_update on public.requests;
create trigger guard_request_update
    before update on public.requests
    for each row execute function public.guard_request_update();

-- ---------------------------------------------------------------------------
-- 3) admin role immutability (no self-demotion through the admin panel)
-- ---------------------------------------------------------------------------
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
