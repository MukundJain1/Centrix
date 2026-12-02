-- Add 1-tap Baseline & Multi-Month Split flags to transactions and merchant_rules
ALTER TABLE public.transactions
    ADD COLUMN IF NOT EXISTS is_fixed_bill BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS spread_months SMALLINT NOT NULL DEFAULT 1;

ALTER TABLE public.transactions
    DROP CONSTRAINT IF EXISTS transactions_spread_months_check;
ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_spread_months_check
    CHECK (spread_months BETWEEN 1 AND 24);

ALTER TABLE public.merchant_rules
    ADD COLUMN IF NOT EXISTS is_fixed_bill BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS spread_months SMALLINT NOT NULL DEFAULT 1;

ALTER TABLE public.merchant_rules
    DROP CONSTRAINT IF EXISTS merchant_rules_spread_months_check;
ALTER TABLE public.merchant_rules
    ADD CONSTRAINT merchant_rules_spread_months_check
    CHECK (spread_months BETWEEN 1 AND 24);
