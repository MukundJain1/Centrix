import re
import uuid

from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from .models import MerchantRule
from .timeutil import utcnow

VALID_CATEGORIES = {
    "Food",
    "Subscriptions",
    "Gym",
    "Fuel",
    "Transport",
    "Bills",
    "Shopping",
    "Health",
    "Other",
}

_KEYWORD_MAP: list[tuple[str, tuple[str, ...]]] = [
    (
        "Subscriptions",
        (
            "netflix",
            "spotify",
            "youtube",
            "primevideo",
            "amazon prime",
            "hotstar",
            "jiohotstar",
            "disney",
            "sonyliv",
            "zee5",
            "apple.com/bill",
            "google play",
            "chatgpt",
            "openai",
            "claude",
            "icloud",
            "canva",
        ),
    ),
    (
        "Gym",
        (
            "gym",
            "cult",
            "cultfit",
            "fitpass",
            "fitness",
            "crossfit",
            "yoga",
            "pilates",
        ),
    ),
    (
        "Food",
        (
            "zomato",
            "swiggy",
            "blinkit",
            "zepto",
            "instamart",
            "bigbasket",
            "dominos",
            "pizza",
            "mcdonald",
            "kfc",
            "burger",
            "subway",
            "starbucks",
            "cafe",
            "coffee",
            "chai",
            "tea",
            "bakery",
            "tiffin",
            "biryani",
            "restaurant",
            "dhaba",
            "bistro",
            "kitchen",
            "sweet",
            "mithai",
            "juice",
            "eatsure",
            "behrouz",
            "faasos",
            "udupi",
            "dosa",
            "idli",
        ),
    ),
    (
        "Fuel",
        (
            "indianoil",
            "indian oil",
            "bpcl",
            "bharat petroleum",
            "hpcl",
            "hindustan petroleum",
            "shell",
            "nayara",
            "petrol",
            "diesel",
            "fuel",
            "cng",
            "fastag",
        ),
    ),
    (
        "Transport",
        (
            "uber",
            "ola",
            "rapido",
            "namma yatri",
            "indrive",
            "metro",
            "bmrcl",
            "dmrc",
            "irctc",
            "redbus",
            "abhibus",
            "makemytrip",
            "goibibo",
            "indigo",
            "air india",
            "akasa",
            "cab",
            "railway",
            "parking",
        ),
    ),
    (
        "Bills",
        (
            "airtel",
            "jio",
            "vodafone",
            "bsnl",
            "bescom",
            "tsspdcl",
            "tgspdcl",
            "mahavitaran",
            "tata power",
            "adani electricity",
            "electricity",
            "broadband",
            "act fibernet",
            "hathway",
            "gas",
            "igl",
            "mgl",
            "water",
            "lic",
            "insurance",
            "postpaid",
            "dth",
            "tata play",
        ),
    ),
    (
        "Shopping",
        (
            "amazon",
            "flipkart",
            "myntra",
            "ajio",
            "zudio",
            "trent",
            "dmart",
            "reliance",
            "smart bazaar",
            "croma",
            "vijay sales",
            "decathlon",
            "nykaa",
            "meesho",
            "lenskart",
            "ikea",
            "westside",
            "pantaloons",
        ),
    ),
    (
        "Health",
        (
            "pharmacy",
            "medplus",
            "apollo",
            "1mg",
            "pharmeasy",
            "netmeds",
            "hospital",
            "clinic",
            "diagnostic",
            "thyrocare",
            "lal path",
            "dental",
            "chemist",
            "medical",
            "health",
        ),
    ),
]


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


async def classify_payee(
    session: AsyncSession,
    user_id: uuid.UUID,
    merchant: str,
    payee_vpa: str | None = None,
) -> tuple[str, str, str | None]:
    """Returns (category, normalized_payee, normalized_vpa)."""
    norm_name = normalize_payee(merchant)
    norm_vpa = normalize_vpa(payee_vpa)
    keys = build_rule_keys(norm_name, norm_vpa)

    # Layer 1: User-specific saved rules (matches VPA first, then display name)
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
            if key in by_key and by_key[key] in VALID_CATEGORIES:
                return by_key[key], norm_name, norm_vpa

    # Layer 2: Deterministic Indian merchant/brand keyword matching
    searchable = f"{norm_name} {norm_vpa or ''}".strip()
    for category, keywords in _KEYWORD_MAP:
        for kw in keywords:
            if kw in searchable:
                return category, norm_name, norm_vpa

    # Layer 3: Safe fallback for unknown personal UPI accounts
    return "Other", norm_name, norm_vpa


async def save_merchant_rule(
    session: AsyncSession,
    user_id: uuid.UUID,
    normalized_payee: str,
    payee_vpa: str | None,
    category: str,
) -> None:
    if category not in VALID_CATEGORIES:
        return
    keys = build_rule_keys(normalized_payee, payee_vpa)
    now = utcnow()
    for key in keys:
        stmt = (
            pg_insert(MerchantRule)
            .values(
                id=uuid.uuid4(),
                user_id=user_id,
                match_key=key,
                category=category,
                created_at=now,
                updated_at=now,
            )
            .on_conflict_do_update(
                constraint="uq_merchant_rules_user_key",
                set_={"category": category, "updated_at": now},
            )
        )
        await session.execute(stmt)