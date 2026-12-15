from datetime import date, datetime
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, Field

# ------------------------------------------------------------------- auth


class PhoneIn(BaseModel):
    dial_code: str = Field(pattern=r"^\+?\d{1,4}$", examples=["+91"])
    phone: str = Field(min_length=4, max_length=20, examples=["9876543210"])
    country_iso: str = Field(default="IN", min_length=2, max_length=2)


class OtpVerifyIn(PhoneIn):
    code: str = Field(pattern=r"^\d{4,8}$")


class RegisterIn(BaseModel):
    registration_token: str
    pin: str = Field(pattern=r"^\d{4,6}$")
    device_label: str | None = Field(default=None, max_length=80)


class LoginIn(PhoneIn):
    pin: str = Field(pattern=r"^\d{4,6}$")
    device_label: str | None = Field(default=None, max_length=80)


class RefreshIn(BaseModel):
    refresh_token: str


class OtpSentOut(BaseModel):
    expires_in: int
    resend_in: int
    dev_hint: str | None = None


class RegistrationTokenOut(BaseModel):
    registration_token: str
    expires_in: int


# --------------------------------------------------------------------- me


class OnboardingOut(BaseModel):
    baseline_done: bool
    cycle_done: bool


class MeOut(BaseModel):
    id: str
    phone: str
    country_iso: str
    full_name: str | None = None
    age: int | None = None
    date_of_birth: date | None = None
    gender: str | None = None
    occupation: str | None = None
    currency: str
    monthly_surplus: float | None
    daily_limit: float | None
    payday: int | None
    created_at: datetime
    onboarding: OnboardingOut


class PinVerifyIn(BaseModel):
    pin: str = Field(pattern=r"^\d{4,6}$")


class PinVerifyOut(BaseModel):
    verified: bool = True


class SettingsOut(BaseModel):
    grouping: Literal["auto", "indian", "international"]
    week_start: Literal["monday", "sunday", "saturday"]
    default_calendar_view: Literal["week", "month"]
    budget_alerts: bool
    alert_threshold: int
    daily_reminder: bool
    reminder_minutes: int
    app_lock: bool
    hide_balances: bool
    payday: int | None


class SettingsUpdateIn(BaseModel):
    grouping: Literal["auto", "indian", "international"] = "auto"
    week_start: Literal["monday", "sunday", "saturday"] = "monday"
    default_calendar_view: Literal["week", "month"] = "week"
    budget_alerts: bool = True
    alert_threshold: int = Field(default=80, ge=50, le=100)
    daily_reminder: bool = False
    reminder_minutes: int = Field(default=1260, ge=0, le=1439)
    app_lock: bool = False
    hide_balances: bool = False
    payday: int | None = Field(default=None, ge=1, le=31)


class ProfileUpdateIn(BaseModel):
    full_name: str | None = Field(default=None, max_length=80)
    age: int | None = Field(default=None, ge=1, le=999)
    date_of_birth: date | None = None
    gender: str | None = Field(default=None, max_length=32)
    occupation: str | None = Field(default=None, max_length=60)


class AuthOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: MeOut


# --------------------------------------------------------------- baseline


class ItemIO(BaseModel):
    name: str = Field(default="", max_length=60)
    amount: Decimal = Field(
        default=Decimal("0"), ge=0, le=Decimal("9999999999"), decimal_places=2
    )


class CategoryIO(BaseModel):
    title: str = Field(default="", max_length=60)
    is_income: bool = False
    is_custom: bool = False
    items: list[ItemIO] = Field(default_factory=list, max_length=50)


class BaselineIn(BaseModel):
    currency: str = Field(default="₹", min_length=1, max_length=8)
    categories: list[CategoryIO] = Field(max_length=30)


class ItemOut(BaseModel):
    name: str
    amount: float


class CategoryOut(BaseModel):
    title: str
    is_income: bool
    is_custom: bool
    items: list[ItemOut]


class BaselineOut(BaseModel):
    currency: str
    categories: list[CategoryOut]
    monthly_surplus: float | None
    daily_limit: float | None


class CycleIn(BaseModel):
    payday: int = Field(ge=1, le=31)
    current_balance: Decimal = Field(gt=0, le=Decimal("9999999999"), decimal_places=2)
    client_date: date | None = None


# ----------------------------------------------------------- transactions


class CategoryAlertTriggeredOut(BaseModel):
    category: str
    monthly_limit: float
    spent_this_month: float
    used_pct: int
    is_exceeded: bool


class TransactionIn(BaseModel):
    amount: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    merchant: str = Field(min_length=1, max_length=120)
    payee_vpa: str | None = Field(default=None, max_length=120)
    category: str | None = Field(default=None, max_length=32)
    tx_type: Literal["expense", "income", "moved"] = "expense"
    payment_mode: Literal["upi", "cash", "card", "bank"] | None = None
    note: str | None = Field(default=None, max_length=240)
    is_fixed_bill: bool | None = None
    spread_months: int | None = Field(default=None, ge=1, le=24)
    source: str = Field(default="manual", max_length=24)
    utr_ref: str | None = Field(default=None, max_length=64)
    raw_note: str | None = None
    occurred_at: datetime | None = None


class TransactionUpdateIn(BaseModel):
    category: str | None = Field(default=None, min_length=1, max_length=32)
    tx_type: Literal["expense", "income", "moved"] | None = None
    payment_mode: Literal["upi", "cash", "card", "bank"] | None = None
    note: str | None = Field(default=None, max_length=240)
    is_fixed_bill: bool | None = None
    spread_months: int | None = Field(default=None, ge=1, le=24)
    remember_rule: bool = True
    apply_to_past_other: bool = True


class TransactionOut(BaseModel):
    id: str
    amount: float
    merchant: str
    payee_vpa: str | None
    category: str
    tx_type: str = "expense"
    payment_mode: str = "upi"
    note: str | None = None
    is_fixed_bill: bool = False
    spread_months: int = 1
    source: str
    utr_ref: str | None
    occurred_at: datetime
    budget_alert: CategoryAlertTriggeredOut | None = None


# --------------------------------------------------------------- passbook


class PassbookOut(BaseModel):
    window_label: str
    flow: str
    spending_total: float
    income_total: float
    moved_total: float
    net_flow: float
    total_count: int
    transactions: list[TransactionOut]


# ---------------------------------------------------------------- summary


class BucketPointOut(BaseModel):
    label: str
    amount: float
    count: int


class RankedSpendOut(BaseModel):
    key: str
    amount: float
    count: int
    avg_amount: float
    share_pct: int


class SourceBreakdownOut(BaseModel):
    source: str
    label: str
    amount: float
    count: int
    share_pct: int


class SummaryOut(BaseModel):
    granularity: str
    window_label: str
    unit: str
    current_label: str
    previous_label: str
    total_spent: float
    tx_count: int
    avg_per_bucket: float
    current_bucket_spent: float
    previous_bucket_spent: float
    change_pct: int | None
    daily_limit: float | None
    period_budget: float | None
    weekday_avg: float
    weekend_avg: float
    non_expense_total: float = 0.0
    non_expense_count: int = 0
    total_outflow: float = 0.0
    buckets: list[BucketPointOut]
    by_category: list[RankedSpendOut]
    by_merchant: list[RankedSpendOut]
    by_non_expense_category: list[RankedSpendOut] = []
    by_non_expense_merchant: list[RankedSpendOut] = []
    by_source: list[SourceBreakdownOut]


class CategorySummaryOut(BaseModel):
    category: str
    counts_as_expense: bool = True
    granularity: str
    window_label: str
    unit: str
    category_total: float
    overall_total: float
    share_of_overall_pct: int
    tx_count: int
    avg_per_tx: float
    buckets: list[BucketPointOut]
    merchants: list[RankedSpendOut]
    merchant_series: dict[str, list[float]]
    transactions: list[TransactionOut]


# ------------------------------------------------------- statement import


class StatementRowPreviewOut(BaseModel):
    row_index: int
    occurred_date: str
    amount: float
    merchant: str
    payee_vpa: str | None
    utr_ref: str | None
    tx_type: str = "expense"
    suggested_category: str
    is_duplicate: bool
    raw_narration: str


class StatementPreviewOut(BaseModel):
    file_name: str
    detected_format: str
    total_rows_parsed: int
    new_count: int
    duplicate_count: int
    total_new_amount: float
    rows: list[StatementRowPreviewOut]


class StatementConfirmRowIn(BaseModel):
    occurred_date: str = Field(min_length=10, max_length=10)
    amount: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    merchant: str = Field(min_length=1, max_length=120)
    payee_vpa: str | None = Field(default=None, max_length=120)
    utr_ref: str | None = Field(default=None, max_length=64)
    tx_type: Literal["expense", "income", "moved"] = "expense"
    category: str = Field(min_length=1, max_length=32)
    raw_narration: str | None = None
    remember_category: bool = False


class StatementConfirmIn(BaseModel):
    rows: list[StatementConfirmRowIn]


class StatementConfirmOut(BaseModel):
    imported_count: int
    skipped_duplicates: int
    total_imported_amount: float


# ------------------------------------------------------------- categories


class CategoryItemOut(BaseModel):
    id: str | None
    builtin_key: str | None = None
    name: str
    icon_key: str
    color_hex: str
    counts_as_expense: bool
    is_custom: bool
    is_edited: bool = False


class CustomCategoryIn(BaseModel):
    name: str = Field(min_length=1, max_length=32)
    icon_key: str = Field(default="category", max_length=32)
    color_hex: str = Field(default="#22D0B4", max_length=12)
    counts_as_expense: bool = True


class CustomCategoryUpdateIn(BaseModel):
    counts_as_expense: bool | None = None
    name: str | None = Field(default=None, min_length=1, max_length=32)
    icon_key: str | None = Field(default=None, max_length=32)
    color_hex: str | None = Field(default=None, max_length=12)


class MerchantRecategorizeIn(BaseModel):
    merchant: str = Field(min_length=1, max_length=120)
    from_category: str | None = Field(default=None, max_length=32)
    to_category: str = Field(min_length=1, max_length=32)
    remember_rule: bool = True


class MerchantRecategorizeOut(BaseModel):
    updated_count: int


class BatchImportOut(BaseModel):
    imported_count: int
    skipped_duplicates: int


# -------------------------------------------------------- category budgets


class CategoryBudgetIn(BaseModel):
    category: str = Field(min_length=1, max_length=32)
    monthly_limit: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    alert_pct: int = Field(default=80, ge=50, le=100)


class CategoryBudgetOut(BaseModel):
    id: str
    category: str
    monthly_limit: float
    alert_pct: int
    spent_this_month: float
    remaining: float
    used_pct: int
    status: Literal["ok", "warning", "exceeded"]


class UnbudgetedCategorySpendOut(BaseModel):
    category: str
    spent_this_month: float
    tx_count: int


class LimitsOverviewOut(BaseModel):
    month_label: str
    daily_limit: float | None
    monthly_surplus: float | None
    total_budgeted: float
    total_spent_in_budgeted: float
    budgets: list[CategoryBudgetOut]
    unbudgeted_with_spend: list[UnbudgetedCategorySpendOut]


# ---------------------------------------------------------- savings vault


class SavingsGoalIn(BaseModel):
    title: str = Field(min_length=1, max_length=60)
    goal_type: Literal["house", "car", "emergency", "vacation", "gadget", "custom"] = "custom"
    icon_key: str = Field(default="savings", max_length=32)
    color_hex: str = Field(default="#22D0B4", max_length=12)
    target_amount: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    target_date: date | None = None
    pin_locked: bool = False
    is_primary: bool = False


class SavingsGoalUpdateIn(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=60)
    icon_key: str | None = Field(default=None, max_length=32)
    color_hex: str | None = Field(default=None, max_length=12)
    target_amount: Decimal | None = Field(default=None, gt=0, max_digits=14, decimal_places=2)
    target_date: date | None = None
    pin_locked: bool | None = None
    is_primary: bool | None = None


class SavingsGoalOut(BaseModel):
    id: str
    title: str
    goal_type: str
    icon_key: str
    color_hex: str
    target_amount: float
    saved_amount: float
    remaining_amount: float
    progress_pct: int
    milestone_reached: int
    target_date: date | None
    days_left: int | None
    required_daily_pace: float | None
    required_monthly_pace: float | None
    pin_locked: bool
    is_primary: bool


class VaultEntryIn(BaseModel):
    entry_type: Literal["deposit", "withdraw", "surplus_lock", "craving_boost", "roundup"] = "deposit"
    amount: Decimal = Field(gt=0, max_digits=14, decimal_places=2)
    note: str | None = Field(default=None, max_length=120)
    occurred_date: date | None = None


class VaultEntryOut(BaseModel):
    id: str
    goal_id: str
    goal_title: str
    entry_type: str
    amount: float
    note: str | None
    occurred_date: date
    created_at: datetime

class FirebaseVerifyIn(BaseModel):
    id_token: str
    country_iso: str = "IN"

class VaultEntryActionOut(BaseModel):
    entry: VaultEntryOut
    goal: SavingsGoalOut
    new_milestone_unlocked: int | None = None

class VaultEntriesBulkDeleteIn(BaseModel):
    entry_ids: list[str] = Field(min_length=1, max_length=100)

class VaultDashboardOut(BaseModel):
    total_vault_saved: float
    saved_this_month: float
    today_daily_limit: float | None
    today_spent: float
    today_available_surplus: float
    today_already_locked: float
    yesterday_date: date | None = None
    yesterday_spent: float = 0.0
    yesterday_available_surplus: float = 0.0
    yesterday_already_locked: float = 0.0
    cycle_surplus_locked: float = 0.0
    goals: list[SavingsGoalOut]
    recent_entries: list[VaultEntryOut]

