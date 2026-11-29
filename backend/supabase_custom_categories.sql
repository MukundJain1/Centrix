CREATE TABLE IF NOT EXISTS public.custom_categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    name VARCHAR(32) NOT NULL,
    icon_key VARCHAR(32) NOT NULL DEFAULT 'category',
    color_hex VARCHAR(12) NOT NULL DEFAULT '#22D0B4',
    counts_as_expense BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_custom_categories_user_name UNIQUE (user_id, name)
);

CREATE INDEX IF NOT EXISTS ix_custom_categories_user_id
    ON public.custom_categories(user_id);
