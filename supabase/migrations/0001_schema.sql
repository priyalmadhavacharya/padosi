-- ============================================================================
-- LocalPulse → Supabase · Migration 0001 — schema foundation
--
-- Tables mirror the SQLAlchemy models that previously lived in backend/
-- (app/models). PostGIS geography columns are GENERATED from plain lat/lng so
-- clients insert plain coordinates while geo queries stay database-side and
-- indexable.
-- ============================================================================

create extension if not exists postgis;

-- ---------------------------------------------------------------------------
-- localities — public reference data (society/neighbourhood anchor)
-- ---------------------------------------------------------------------------
create table if not exists public.localities (
    id         uuid primary key default gen_random_uuid(),
    name       text not null unique,
    city       text not null,
    state      text not null default 'Maharashtra',
    lat        double precision not null,
    lng        double precision not null,
    created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- profiles — one row per auth.users account (created by trigger on signup)
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
    id              uuid primary key references auth.users (id) on delete cascade,
    email           text not null,
    full_name       text not null default '',
    phone           text,
    phone_verified  boolean not null default false,
    govt_id_verified boolean not null default false,
    role            text not null default 'individual'
                    check (role in ('individual', 'business', 'community', 'admin')),
    about           text,
    locality_id     uuid references public.localities (id) on delete set null,
    created_at      timestamptz not null default now()
);

create index if not exists profiles_role_idx on public.profiles (role);
create index if not exists profiles_locality_idx on public.profiles (locality_id);

-- ---------------------------------------------------------------------------
-- feed_posts — Nearby Right Now
-- ---------------------------------------------------------------------------
create table if not exists public.feed_posts (
    id             uuid primary key default gen_random_uuid(),
    user_id        uuid not null references public.profiles (id) on delete cascade,
    category       text not null check (category in ('traffic', 'civic', 'safety', 'utility', 'event', 'other')),
    text           text not null check (char_length(text) between 1 and 2000),
    lat            double precision not null,
    lng            double precision not null,
    location       geography(Point, 4326) generated always as
                   (ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography) stored,
    created_at     timestamptz not null default now(),
    expires_at     timestamptz not null,
    confirm_count  integer not null default 0 check (confirm_count >= 0),
    resolved       boolean not null default false,
    resolved_at    timestamptz,
    urgent         boolean not null default false
);

create index if not exists feed_posts_location_idx on public.feed_posts using gist (location);
create index if not exists feed_posts_user_idx on public.feed_posts (user_id);
create index if not exists feed_posts_expires_idx on public.feed_posts (expires_at);
create index if not exists feed_posts_category_idx on public.feed_posts (category);

-- ---------------------------------------------------------------------------
-- feed_post_confirms — one user, one "still happening?" vote per post
-- ---------------------------------------------------------------------------
create table if not exists public.feed_post_confirms (
    id         uuid primary key default gen_random_uuid(),
    post_id    uuid not null references public.feed_posts (id) on delete cascade,
    user_id    uuid not null references public.profiles (id) on delete cascade,
    created_at timestamptz not null default now(),
    constraint uq_feed_confirm_post_user unique (post_id, user_id)
);

-- ---------------------------------------------------------------------------
-- requests — Need It Now board
-- ---------------------------------------------------------------------------
create table if not exists public.requests (
    id         uuid primary key default gen_random_uuid(),
    user_id    uuid not null references public.profiles (id) on delete cascade,
    type       text not null check (type in ('borrow_lend', 'ride_share', 'spare_item', 'other')),
    text       text not null check (char_length(text) between 1 and 2000),
    lat        double precision not null,
    lng        double precision not null,
    location   geography(Point, 4326) generated always as
               (ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography) stored,
    needed_by  timestamptz not null,
    status     text not null default 'open' check (status in ('open', 'fulfilled', 'expired')),
    created_at timestamptz not null default now()
);

create index if not exists requests_location_idx on public.requests using gist (location);
create index if not exists requests_user_idx on public.requests (user_id);
create index if not exists requests_needed_by_idx on public.requests (needed_by);
create index if not exists requests_status_idx on public.requests (status);

-- ---------------------------------------------------------------------------
-- request_replies — per-request thread
-- ---------------------------------------------------------------------------
create table if not exists public.request_replies (
    id         uuid primary key default gen_random_uuid(),
    request_id uuid not null references public.requests (id) on delete cascade,
    user_id    uuid not null references public.profiles (id) on delete cascade,
    message    text not null check (char_length(message) between 1 and 2000),
    created_at timestamptz not null default now()
);

create index if not exists request_replies_request_idx on public.request_replies (request_id);
create index if not exists request_replies_user_idx on public.request_replies (user_id);

-- ---------------------------------------------------------------------------
-- provider_profiles — Verified Help directory
-- ---------------------------------------------------------------------------
create table if not exists public.provider_profiles (
    id                uuid primary key default gen_random_uuid(),
    user_id           uuid not null unique references public.profiles (id) on delete cascade,
    category          text not null check (category in ('cook', 'maid', 'tutor', 'plumber', 'electrician', 'dog_walker', 'other')),
    tagline           text not null check (char_length(tagline) between 1 and 200),
    price_range       text,
    availability      text,
    service_area_km   double precision not null default 3.0,
    lat               double precision not null,
    lng               double precision not null,
    location          geography(Point, 4326) generated always as
                      (ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography) stored,
    verified          boolean not null default false,
    verification_count integer not null default 0 check (verification_count >= 0),
    created_at        timestamptz not null default now()
);

create index if not exists provider_profiles_location_idx on public.provider_profiles using gist (location);
create index if not exists provider_profiles_category_idx on public.provider_profiles (category);

-- ---------------------------------------------------------------------------
-- reviews — text-mandatory, one per reviewer per provider
-- ---------------------------------------------------------------------------
create table if not exists public.reviews (
    id          uuid primary key default gen_random_uuid(),
    provider_id uuid not null references public.provider_profiles (id) on delete cascade,
    reviewer_id uuid not null references public.profiles (id) on delete cascade,
    rating      integer not null check (rating between 1 and 5),
    text        text not null,
    created_at  timestamptz not null default now(),
    constraint uq_review_provider_reviewer unique (provider_id, reviewer_id)
);

create index if not exists reviews_provider_idx on public.reviews (provider_id);

-- ---------------------------------------------------------------------------
-- conversations — private 1:1 threads (pair normalized by trigger)
-- ---------------------------------------------------------------------------
create table if not exists public.conversations (
    id              uuid primary key default gen_random_uuid(),
    user_a_id       uuid not null references public.profiles (id) on delete cascade,
    user_b_id       uuid not null references public.profiles (id) on delete cascade,
    created_at      timestamptz not null default now(),
    last_message_at timestamptz not null default now(),
    constraint uq_conversation_pair unique (user_a_id, user_b_id),
    constraint chk_conversation_distinct check (user_a_id <> user_b_id)
);

-- ---------------------------------------------------------------------------
-- messages
-- ---------------------------------------------------------------------------
create table if not exists public.messages (
    id              uuid primary key default gen_random_uuid(),
    conversation_id uuid not null references public.conversations (id) on delete cascade,
    sender_id       uuid not null references public.profiles (id) on delete cascade,
    body            text not null check (char_length(body) between 1 and 4000),
    created_at      timestamptz not null default now(),
    read_at         timestamptz
);

create index if not exists messages_conversation_idx on public.messages (conversation_id, created_at);

-- ---------------------------------------------------------------------------
-- booking_requests — customer → provider contact requests
-- ---------------------------------------------------------------------------
create table if not exists public.booking_requests (
    id          uuid primary key default gen_random_uuid(),
    provider_id uuid not null references public.provider_profiles (id) on delete cascade,
    customer_id uuid not null references public.profiles (id) on delete cascade,
    message     text not null check (char_length(message) between 1 and 2000),
    status      text not null default 'new' check (status in ('new', 'accepted', 'declined')),
    reply       text,
    created_at  timestamptz not null default now()
);

create index if not exists booking_requests_provider_idx on public.booking_requests (provider_id);
create index if not exists booking_requests_customer_idx on public.booking_requests (customer_id);

-- ---------------------------------------------------------------------------
-- reports — abuse queue (admin only)
-- ---------------------------------------------------------------------------
create table if not exists public.reports (
    id          uuid primary key default gen_random_uuid(),
    reporter_id uuid not null references public.profiles (id) on delete cascade,
    target_type text not null check (target_type in ('feed', 'request', 'provider')),
    target_id   uuid not null,
    reason      text not null check (char_length(reason) between 1 and 300),
    created_at  timestamptz not null default now()
);

create index if not exists reports_created_idx on public.reports (created_at desc);
