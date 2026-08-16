-- ============================================================================
-- LocalPulse → Supabase · Migration 0005 — OPTIONAL maintenance jobs
--
-- Replaces the old Celery periodic tasks. Everything here is optional:
-- the app already filters expired requests and stale feed posts at query
-- time, so these jobs only keep the tables tidy.
--
-- Before running: enable pg_cron in the Supabase dashboard
-- (Database → Extensions → pg_cron) or these statements will fail.
-- ============================================================================

create extension if not exists pg_cron;

-- Flip open "Need It Now" requests to expired once their deadline passes
-- (visibility is already filtered at query time; this keeps status tidy).
select cron.schedule(
    'expire-requests',
    '*/5 * * * *',
    $$ update public.requests set status = 'expired' where status = 'open' and needed_by < now(); $$
);

-- Purge feed posts older than 7 days past expiry so the "pulse" stays short-lived.
select cron.schedule(
    'purge-stale-feed-posts',
    '0 3 * * *',
    $$ delete from public.feed_posts where expires_at < now() - interval '7 days'; $$
);
