import re
import uuid

from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from .models import CustomCategory, MerchantRule
from .timeutil import utcnow

BUILTIN_CATEGORIES: list[dict[str, object]] = [
    {"name": "Food", "icon_key": "restaurant", "color_hex": "#E2725B", "counts_as_expense": True},
    {"name": "Entertainment", "icon_key": "movie", "color_hex": "#FF7043", "counts_as_expense": True},
    {"name": "Laundry", "icon_key": "laundry", "color_hex": "#29B6F6", "counts_as_expense": True},
    {"name": "Subscriptions", "icon_key": "subscriptions", "color_hex": "#EC407A", "counts_as_expense": True},
    {"name": "Gym", "icon_key": "fitness", "color_hex": "#26A69A", "counts_as_expense": True},
    {"name": "Fuel", "icon_key": "fuel", "color_hex": "#F2A65A", "counts_as_expense": True},
    {"name": "Shopping", "icon_key": "shopping", "color_hex": "#9B7EDE", "counts_as_expense": True},
    {"name": "Transport", "icon_key": "car", "color_hex": "#4FC3F7", "counts_as_expense": True},
    {"name": "Bills", "icon_key": "receipt", "color_hex": "#66BB6A", "counts_as_expense": True},
    {"name": "Health", "icon_key": "favorite", "color_hex": "#EF5350", "counts_as_expense": True},
    {"name": "Friends & Family", "icon_key": "family", "color_hex": "#FFD54F", "counts_as_expense": False},
    {"name": "Other", "icon_key": "category", "color_hex": "#90A4AE", "counts_as_expense": True},
]

VALID_CATEGORIES: set[str] = {str(c["name"]) for c in BUILTIN_CATEGORIES}
BUILTIN_EXPENSE_FLAGS: dict[str, bool] = {
    str(c["name"]): bool(c["counts_as_expense"]) for c in BUILTIN_CATEGORIES
}

_KEYWORD_MAP: list[tuple[str, tuple[str, ...]]] = [
    (
        "Entertainment",
        (
            "bookmyshow", "pvr", "inox", "cinepolis", "cinema", "movie",
            "multiplex", "district", "paytm insider", "steam", "playstation",
            "xbox", "gaming", "wonderla", "imagica", "bowling", "arcade",
        ),
    ),
    (
        "Laundry",
        (
            "laundry", "dry clean", "dryclean", "uclean", "tumbledry",
            "wash", "ironing", "dhobi", "fabrico", "pressto",
        ),
    ),
    (
        "Subscriptions",
        (
            "netflix", "spotify", "youtube", "primevideo", "amazon prime",
            "hotstar", "jiohotstar", "disney", "sonyliv", "zee5",
            "apple.com/bill", "google play", "chatgpt", "openai", "claude",
            "icloud", "canva",
        ),
    ),
    (
        "Gym",
        (
            "gym", "cult", "cultfit", "fitpass", "fitness", "crossfit",
            "yoga", "pilates",
        ),
    ),
    (
        "Food",
        (
            "zomato", "swiggy", "blinkit", "zepto", "instamart", "bigbasket",
            "dominos", "pizza", "mcdonald", "kfc", "burger", "subway",
            "starbucks", "cafe", "coffee", "chai", "tea", "bakery", "tiffin",
            "biryani", "restaurant", "dhaba", "bistro", "kitchen", "sweet",
            "mithai", "juice", "eatsure", "behrouz", "faasos", "udupi",
            "dosa", "idli",
        ),
    ),
    (
        "Fuel",
        (
            "indianoil", "indian oil", "bpcl", "bharat petroleum", "hpcl",
            "hindustan petroleum", "shell", "nayara", "petrol", "diesel",
            "fuel", "cng", "fastag",
        ),
    ),
    (
        "Transport",
        (
            "uber", "ola", "rapido", "namma yatri", "indrive", "metro",
            "bmrcl", "dmrc", "irctc", "redbus", "abhibus", "makemytrip",
            "goibibo", "indigo", "air india", "akasa", "cab", "railway",
            "parking",
        ),
    ),
    (
        "Bills",
        (
            "airtel", "jio", "vodafone", "bsnl", "bescom", "tsspdcl",
            "tgspdcl", "mahavitaran", "tata power", "adani electricity",
            "electricity", "broadband", "act fibernet", "hathway", "gas",
            "igl", "mgl", "water", "lic", "insurance", "postpaid", "dth",
            "tata play",
        ),
    ),
    (
        "Shopping",
        (
            "amazon", "flipkart", "myntra", "ajio", "zudio", "trent",
            "dmart", "reliance", "smart bazaar", "croma", "vijay sales",
            "decathlon", "nykaa", "meesho", "lenskart", "ikea", "westside",
            "pantaloons",
        ),
    ),
    (
        "Health",
        (
            "pharmacy", "medplus", "apollo", "1mg", "pharmeasy", "netmeds",
            "hospital", "clinic", "diagnostic", "thyrocare", "lal path",
            "dental", "chemist", "medical", "health",
        ),
    ),
]

_ATM_OR_SELF_KEYWORDS = (
    "atm withdrawal",
    "atm wdl",
    "cash withdrawal",
    "self transfer",
    "own account",
    "own a/c",
    "internal transfer",
)


def classify_income_label(searchable: str) -> str:
    s = searchable.lower()
    if any(k in s for k in ("salary", "payroll", "stipend", "wages")):
        return "Salary"
    if any(k in s for k in ("refund", "reversal", "rev-", "returned")):
        return "Refund"
    if any(k in s for k in ("cashback", "reward", "int.pd", "interest", "dividend")):
        return "Cashback & Interest"
    return "Payback & Family"


def normalize_payee(merchant: str) -> str:
    cleaned = re.sub(r"[^a-z0-9\s@._-]", " ", merchant.lower())
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned[:120] or "unknown"


def normalize_vpa(vpa: str | None) -> str | None:
    if not vpa:
        return None
    cleaned = vpa.strip().lower()
    return cleaned[:120] if "@" in cleaned else None


def build_rule_keys(normalized_payee: str, payee_vpa: str | None) -> list[str]:
    keys: list[str] = []
    if payee_vpa:
        keys.append(f"vpa:{payee_vpa}")
    if normalized_payee and normalized_payee != "unknown":
        keys.append(f"name:{normalized_payee}")
    return keys


async def get_user_category_state(
    session: AsyncSession, user_id: uuid.UUID
) -> tuple[dict[str, bool], dict[str, str]]:
    rows = (
        await session.scalars(
            select(CustomCategory).where(CustomCategory.user_id == user_id)
        )
    ).all()

    overrides_by_builtin: dict[str, CustomCategory] = {
        r.builtin_key: r for r in rows if r.builtin_key
    }

    flags: dict[str, bool] = {}
    builtin_name_map: dict[str, str] = {}

    for base in BUILTIN_CATEGORIES:
        b_key = str(base["name"])
        ov = overrides_by_builtin.get(b_key)
        if ov is not None:
            flags[ov.name] = bool(ov.counts_as_expense)
            builtin_name_map[b_key] = ov.name
        else:
            flags[b_key] = bool(base["counts_as_expense"])
            builtin_name_map[b_key] = b_key

    for r in rows:
        if not r.builtin_key:
            flags[r.name] = bool(r.counts_as_expense)

    return flags, builtin_name_map


async def get_user_category_flags(
    session: AsyncSession, user_id: uuid.UUID
) -> dict[str, bool]:
    flags, _ = await get_user_category_state(session, user_id)
    return flags


async def lookup_merchant_rule_prefs(
    session: AsyncSession,
    user_id: uuid.UUID,
    normalized_payee: str,
    payee_vpa: str | None,
) -> tuple[bool, int]:
    """Returns saved (is_fixed_bill, spread_months) for this payee if a rule exists."""
    keys = build_rule_keys(normalized_payee, payee_vpa)
    if not keys:
        return False, 1
    rows = (
        await session.scalars(
            select(MerchantRule).where(
                MerchantRule.user_id == user_id,
                MerchantRule.match_key.in_(keys),
            )
        )
    ).all()
    by_key = {r.match_key: r for r in rows}
    for key in keys:
        if key in by_key:
            r = by_key[key]
            return bool(r.is_fixed_bill), max(1, int(r.spread_months or 1))
    return False, 1


async def classify_payee(
    session: AsyncSession,
    user_id: uuid.UUID,
    merchant: str,
    payee_vpa: str | None = None,
    allowed_categories: set[str] | None = None,
    builtin_name_map: dict[str, str] | None = None,
    tx_type: str = "expense",
    raw_note: str | None = None,
) -> tuple[str, str, str | None, str]:
    norm_name = normalize_payee(merchant)
    norm_vpa = normalize_vpa(payee_vpa)
    keys = build_rule_keys(norm_name, norm_vpa)
    valid_set = allowed_categories if allowed_categories is not None else VALID_CATEGORIES
    b_map = builtin_name_map or {}

    searchable = f"{norm_name} {norm_vpa or ''} {(raw_note or '').lower()}".strip()

    if tx_type == "income":
        income_cat = classify_income_label(searchable)
        return income_cat, norm_name, norm_vpa, "income"

    if tx_type == "moved" or any(kw in searchable for kw in _ATM_OR_SELF_KEYWORDS):
        family_cat = b_map.get("Friends & Family", "Friends & Family")
        return family_cat, norm_name, norm_vpa, "moved"

    if keys:
        rows = (
            await session.scalars(
                select(MerchantRule).where(
                    MerchantRule.user_id == user_id,
                    MerchantRule.match_key.in_(keys),
                )
            )
        ).all()
        by_key = {r.match_key: r.category for r in rows}
        for key in keys:
            if key in by_key and by_key[key] in valid_set:
                return by_key[key], norm_name, norm_vpa, "expense"

    for category, keywords in _KEYWORD_MAP:
        for kw in keywords:
            if kw in searchable:
                resolved = b_map.get(category, category)
                return resolved, norm_name, norm_vpa, "expense"

    return b_map.get("Other", "Other"), norm_name, norm_vpa, "expense"


async def save_merchant_rule(
    session: AsyncSession,
    user_id: uuid.UUID,
    normalized_payee: str,
    payee_vpa: str | None,
    category: str,
    allowed_categories: set[str] | None = None,
    is_fixed_bill: bool | None = None,
    spread_months: int | None = None,
) -> None:
    valid_set = allowed_categories if allowed_categories is not None else VALID_CATEGORIES
    if category not in valid_set:
        return
    keys = build_rule_keys(normalized_payee, payee_vpa)
    now = utcnow()
    for key in keys:
        update_vals: dict[str, object] = {"category": category, "updated_at": now}
        if is_fixed_bill is not None:
            update_vals["is_fixed_bill"] = is_fixed_bill
        if spread_months is not None:
            update_vals["spread_months"] = max(1, min(24, spread_months))

        stmt = (
            pg_insert(MerchantRule)
            .values(
                id=uuid.uuid4(),
                user_id=user_id,
                match_key=key,
                category=category,
                is_fixed_bill=bool(is_fixed_bill) if is_fixed_bill is not None else False,
                spread_months=max(1, min(24, spread_months)) if spread_months is not None else 1,
                created_at=now,
                updated_at=now,
            )
            .on_conflict_do_update(
                constraint="uq_merchant_rules_user_key",
                set_=update_vals,
            )
        )
        await session.execute(stmt)
