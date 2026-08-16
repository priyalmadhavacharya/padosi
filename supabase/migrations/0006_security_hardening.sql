-- ============================================================================
-- LocalPulse → Supabase · Migration 0006 — integrity hardening
--
-- RLS already decides WHO may touch a row; these triggers decide WHAT may be
-- changed on that row. Without them a few columns were open to self-serving
-- edits by the row's owner:
--
--   * provider_profiles.verified / verification_count  → a provider could
--     stamp their own profile "Verified by N neighbours".
--   * feed_posts.confirm_count                         → an author could
--     inflate the "N neighbours confirm this" social proof.
--   * feed_posts.expires_at                            → the INSERT policy
--     clamps pulses to 48h, but an UPDATE had no clamp, so an author could
--     extend a post indefinitely.
--   * user_id / created_at on user-owned tables        → ownership & date
--     spoofing (e.g. planting content as someone else).
--
-- Each guard mirrors the existing protect_profile_fields pattern: admin may
-- change anything; the service role (seed script) is exempt; everyone else
-- gets a 42501.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- provider_profiles — verification + ownership are admin-only
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- feed_posts — authors may edit text/category/urgency/resolution, but never
-- the count, ownership, creation date, or a lifetime beyond the 48h clamp.
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- requests — ownership and creation date are admin-only; the author may still
-- mark their own request fulfilled (status/needed_by remain editable).
-- ---------------------------------------------------------------------------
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
