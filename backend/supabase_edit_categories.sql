ALTER TABLE public.custom_categories
ADD COLUMN IF NOT EXISTS builtin_key VARCHAR(32) NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_custom_categories_user_builtin
ON public.custom_categories (user_id, builtin_key)
WHERE builtin_key IS NOT NULL;
