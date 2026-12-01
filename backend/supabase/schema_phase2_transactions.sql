-- =====================================================================
-- PHASE 2 - run this later, when you start on transactions.
-- Designed now so SMS parsing, statement import and manual entry all
-- fit the same table, and so duplicates can be detected.
-- =====================================================================

create table if not exists public.transactions (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.users(id) on delete cascade,
  occurred_at   timestamptz not null,
  amount        numeric(14,2) not null check (amount > 0),
  direction     text not null default 'debit' check (direction in ('debit','credit')),
  category      text not null default 'Other',
  merchant      text not null default '',          -- cleaned name, e.g. "Swiggy"
  merchant_raw  text,                              -- what the SMS/statement said
  source        text not null default 'manual'
                check (source in ('manual','sms','import','aa')),
  status        text not null default 'confirmed'
                check (status in ('confirmed','needs_review')),
  dedupe_key    text,                              -- hash of amount+time+bank ref
  account_last4 varchar(4),
  note          text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);

create index if not exists ix_transactions_user_time
  on public.transactions (user_id, occurred_at desc);

-- The same payment seen twice (bank SMS + UPI app) is stored once.
create unique index if not exists ux_transactions_dedupe
  on public.transactions (user_id, dedupe_key) where dedupe_key is not null;

drop trigger if exists trg_transactions_updated on public.transactions;
create trigger trg_transactions_updated before update on public.transactions
  for each row execute function public.set_updated_at();

alter table public.transactions enable row level security;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on public.transactions from anon, authenticated;
  end if;
end $$;

-- 1. Extend transactions for Passbook (Spend / Income / Moved), Payment Modes & User Notes
ALTER TABLE public.transactions
    ADD COLUMN IF NOT EXISTS tx_type VARCHAR(16) NOT NULL DEFAULT 'expense',
    ADD COLUMN IF NOT EXISTS payment_mode VARCHAR(16) NOT NULL DEFAULT 'upi',
    ADD COLUMN IF NOT EXISTS note TEXT NULL;

ALTER TABLE public.transactions
    DROP CONSTRAINT IF EXISTS transactions_tx_type_check;
ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_tx_type_check
    CHECK (tx_type IN ('expense', 'income', 'moved'));

ALTER TABLE public.transactions
    DROP CONSTRAINT IF EXISTS transactions_payment_mode_check;
ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_payment_mode_check
    CHECK (payment_mode IN ('upi', 'cash', 'card', 'bank'));

CREATE INDEX IF NOT EXISTS ix_transactions_user_type_occurred
    ON public.transactions(user_id, tx_type, occurred_at DESC);

-- 2. Monthly Category Budgets (Limits tab + 80% / 100% alerts)
CREATE TABLE IF NOT EXISTS public.category_budgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    category VARCHAR(32) NOT NULL,
    monthly_limit NUMERIC(14, 2) NOT NULL CHECK (monthly_limit > 0),
    alert_pct SMALLINT NOT NULL DEFAULT 80 CHECK (alert_pct BETWEEN 50 AND 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_category_budgets_user_cat UNIQUE (user_id, category)
);

CREATE INDEX IF NOT EXISTS ix_category_budgets_user_id
    ON public.category_budgets(user_id);

ALTER TABLE public.category_budgets ENABLE ROW LEVEL SECURITY;

-- 3. Goal-Based Savings Vault (Goals + Ledger Entries)
CREATE TABLE IF NOT EXISTS public.savings_goals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    title VARCHAR(60) NOT NULL,
    goal_type VARCHAR(24) NOT NULL DEFAULT 'custom',
    icon_key VARCHAR(32) NOT NULL DEFAULT 'savings',
    color_hex VARCHAR(12) NOT NULL DEFAULT '#22D0B4',
    target_amount NUMERIC(14, 2) NOT NULL CHECK (target_amount > 0),
    saved_amount NUMERIC(14, 2) NOT NULL DEFAULT 0 CHECK (saved_amount >= 0),
    target_date DATE NULL,
    pin_locked BOOLEAN NOT NULL DEFAULT FALSE,
    is_primary BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_savings_goals_user_id
    ON public.savings_goals(user_id);

ALTER TABLE public.savings_goals ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS public.vault_entries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    goal_id UUID NOT NULL REFERENCES public.savings_goals(id) ON DELETE CASCADE,
    entry_type VARCHAR(24) NOT NULL DEFAULT 'deposit',
    amount NUMERIC(14, 2) NOT NULL CHECK (amount > 0),
    note VARCHAR(120) NULL,
    occurred_date DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_vault_entries_user_created
    ON public.vault_entries(user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS ix_vault_entries_goal_id
    ON public.vault_entries(goal_id);

ALTER TABLE public.vault_entries ENABLE ROW LEVEL SECURITY;
