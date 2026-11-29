-- =====================================================================
-- Daily Expense - complete database schema (auth, profile, settings,
-- transactions & auto-categorization rules)
-- Safe to run multiple times.
-- =====================================================================

create table if not exists public.users (
  id                  uuid primary key default gen_random_uuid(),
  phone_e164          varchar(20) not null unique,
  country_iso         varchar(2)  not null default 'IN',
  pin_hash            text        not null,
  failed_pin_attempts integer     not null default 0,
  locked_until        timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);

create table if not exists public.user_profiles (
  user_id               uuid primary key references public.users(id) on delete cascade,
  full_name             varchar(80),
  age                   smallint,
  date_of_birth         date,
  gender                varchar(32),
  occupation            varchar(60),
  currency              varchar(8)  not null default '₹',
  monthly_surplus       numeric(14,2),
  daily_limit           numeric(14,2),
  payday                smallint,
  grouping              varchar(16) not null default 'auto',
  week_start            varchar(12) not null default 'monday',
  default_calendar_view varchar(10) not null default 'week',
  budget_alerts         boolean     not null default true,
  alert_threshold       smallint    not null default 80,
  daily_reminder        boolean     not null default false,
  reminder_minutes      smallint    not null default 1260,
  app_lock              boolean     not null default false,
  hide_balances         boolean     not null default false,
  baseline_completed_at timestamptz,
  cycle_completed_at    timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  constraint payday_range check (payday between 1 and 31),
  constraint age_range check (age between 1 and 999),
  constraint alert_threshold_range check (alert_threshold between 50 and 100),
  constraint reminder_minutes_range check (reminder_minutes between 0 and 1439)
);

-- Upgrade existing user_profiles table if it was created in phase 1
alter table public.user_profiles
  add column if not exists full_name             varchar(80),
  add column if not exists age                   smallint,
  add column if not exists date_of_birth         date,
  add column if not exists gender                varchar(32),
  add column if not exists occupation            varchar(60),
  add column if not exists grouping              varchar(16) not null default 'auto',
  add column if not exists week_start            varchar(12) not null default 'monday',
  add column if not exists default_calendar_view varchar(10) not null default 'week',
  add column if not exists budget_alerts         boolean     not null default true,
  add column if not exists alert_threshold       smallint    not null default 80,
  add column if not exists daily_reminder        boolean     not null default false,
  add column if not exists reminder_minutes      smallint    not null default 1260,
  add column if not exists app_lock              boolean     not null default false,
  add column if not exists hide_balances         boolean     not null default false;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'age_range') then
    alter table public.user_profiles
      add constraint age_range check (age between 1 and 999);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'alert_threshold_range') then
    alter table public.user_profiles
      add constraint alert_threshold_range check (alert_threshold between 50 and 100);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'reminder_minutes_range') then
    alter table public.user_profiles
      add constraint reminder_minutes_range check (reminder_minutes between 0 and 1439);
  end if;
end $$;

create table if not exists public.otp_challenges (
  id          uuid primary key default gen_random_uuid(),
  phone_e164  varchar(20) not null,
  country_iso varchar(2)  not null default 'IN',
  code_hash   text        not null,
  attempts    integer     not null default 0,
  expires_at  timestamptz not null,
  verified_at timestamptz,
  consumed_at timestamptz,
  created_at  timestamptz not null default now()
);
create index if not exists ix_otp_phone_created
  on public.otp_challenges (phone_e164, created_at);

create table if not exists public.refresh_tokens (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.users(id) on delete cascade,
  token_hash   varchar(64) not null unique,
  device_label varchar(80),
  expires_at   timestamptz not null,
  revoked_at   timestamptz,
  created_at   timestamptz not null default now()
);
create index if not exists ix_refresh_tokens_user on public.refresh_tokens (user_id);

create table if not exists public.baseline_categories (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.users(id) on delete cascade,
  title      varchar(60) not null default '',
  is_income  boolean not null default false,
  is_custom  boolean not null default false,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists ix_baseline_categories_user on public.baseline_categories (user_id);

create table if not exists public.baseline_items (
  id          uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.baseline_categories(id) on delete cascade,
  user_id     uuid not null references public.users(id) on delete cascade,
  name        varchar(60) not null default '',
  amount      numeric(14,2) not null default 0,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  constraint amount_non_negative check (amount >= 0)
);
create index if not exists ix_baseline_items_category on public.baseline_items (category_id);
create index if not exists ix_baseline_items_user on public.baseline_items (user_id);

-- ---------------------------------------------------------------------
-- Automated & Statement-Imported Transactions + User Payee Rules
-- ---------------------------------------------------------------------
create table if not exists public.transactions (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.users(id) on delete cascade,
  amount           numeric(14,2) not null,
  merchant         varchar(120) not null,
  normalized_payee varchar(120) not null,
  payee_vpa        varchar(120),
  category         varchar(32) not null default 'Other',
  source           varchar(24) not null default 'manual',
  utr_ref          varchar(64),
  raw_note         text,
  occurred_at      timestamptz not null default now(),
  created_at       timestamptz not null default now(),
  constraint tx_amount_positive check (amount > 0)
);
create index if not exists ix_transactions_user_occurred
  on public.transactions (user_id, occurred_at desc);
create unique index if not exists uq_transactions_user_utr
  on public.transactions (user_id, utr_ref)
  where utr_ref is not null;

create table if not exists public.merchant_rules (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.users(id) on delete cascade,
  match_key  varchar(140) not null,
  category   varchar(32) not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint uq_merchant_rules_user_key unique (user_id, match_key)
);
create index if not exists ix_merchant_rules_user on public.merchant_rules (user_id);

-- Keep updated_at fresh on every update
create or replace function public.set_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

drop trigger if exists trg_users_updated on public.users;
create trigger trg_users_updated before update on public.users
  for each row execute function public.set_updated_at();

drop trigger if exists trg_profiles_updated on public.user_profiles;
create trigger trg_profiles_updated before update on public.user_profiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_merchant_rules_updated on public.merchant_rules;
create trigger trg_merchant_rules_updated before update on public.merchant_rules
  for each row execute function public.set_updated_at();

-- Lock all tables from Supabase public anon/authenticated keys
alter table public.users               enable row level security;
alter table public.user_profiles       enable row level security;
alter table public.otp_challenges      enable row level security;
alter table public.refresh_tokens      enable row level security;
alter table public.baseline_categories enable row level security;
alter table public.baseline_items      enable row level security;
alter table public.transactions        enable row level security;
alter table public.merchant_rules      enable row level security;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on public.users, public.user_profiles, public.otp_challenges,
                  public.refresh_tokens, public.baseline_categories,
                  public.baseline_items, public.transactions,
                  public.merchant_rules from anon, authenticated;
  end if;
end $$;

ALTER TABLE public.transactions
DROP CONSTRAINT IF EXISTS transactions_category_check;

ALTER TABLE public.transactions
ADD CONSTRAINT transactions_category_non_empty
CHECK (char_length(trim(category)) BETWEEN 1 AND 32);

ALTER TABLE public.merchant_rules
DROP CONSTRAINT IF EXISTS merchant_rules_category_check;

ALTER TABLE public.merchant_rules
ADD CONSTRAINT merchant_rules_category_non_empty
CHECK (char_length(trim(category)) BETWEEN 1 AND 32);

ALTER TABLE public.custom_categories
ADD COLUMN IF NOT EXISTS builtin_key VARCHAR(32) NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_custom_categories_user_builtin
ON public.custom_categories (user_id, builtin_key)
WHERE builtin_key IS NOT NULL;