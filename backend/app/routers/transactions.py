import asyncio
import calendar
import re
import time
import uuid
from collections import defaultdict
from collections.abc import Callable, Sequence
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from typing import Any
from fastapi import APIRouter, Depends, File, Form, Query, Response, UploadFile
from sqlalchemy import ColumnElement, delete, func, or_, select, text, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import (
    BUILTIN_CATEGORIES,
    _ATM_OR_SELF_KEYWORDS,
    _KEYWORD_MAP,
    build_rule_keys,
    classify_income_label,
    classify_payee,
    get_user_category_flags,
    get_user_category_state,
    lookup_merchant_rule_prefs,
    normalize_payee,
    normalize_vpa,
    save_merchant_rule,
)
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import CategoryBudget, MerchantRule, Transaction, User, UserProfile
from ..schemas import (
    BatchImportOut,
    BucketPointOut,
    CategoryAlertTriggeredOut,
    CategorySummaryOut,
    MerchantRecategorizeIn,
    MerchantRecategorizeOut,
    PassbookOut,
    RankedSpendOut,
    SourceBreakdownOut,
    StatementConfirmIn,
    StatementConfirmOut,
    StatementPreviewOut,
    StatementRowPreviewOut,
    SummaryOut,
    TransactionIn,
    TransactionOut,
    TransactionUpdateIn,
)
from ..statement_parser import (
    extract_narration_details,
    parse_bank_statement,
    verify_pdf_access,
)
from ..timeutil import as_utc, utcnow

router = APIRouter(prefix="/v1/transactions", tags=["transactions"])

_WEEKDAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
_MONTHS = (
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
)
_SOURCE_LABELS = {
    "upi_notification": "UPI Auto-Capture",
    "notification": "UPI Auto-Capture",
    "sms": "Bank SMS Auto-Read",
    "statement": "Statement Import",
    "manual": "Manual Entry",
}
_INCOME_CATEGORIES = {
    "Salary",
    "Refund",
    "Cashback & Interest",
    "Payback & Family",
}
_CREDIT_HINT_KEYWORDS = (
    "credited",
    "salary",
    "received",
    "deposited",
    "refund",
    "cashback",
    "reversal",
    "bank credit",
)
_PROMO_OR_BALANCE_PHRASES = (
    "balance as on",
    "balance in a/c",
    "balance in your a/c",
    "a/c balance is",
    "account balance is",
    "your balance is",
    "closing balance",
    "opening balance",
    "eod balance",
    "minimum balance",
    "min balance",
    "low balance",
    "personal loan",
    "instant loan",
    "pre-approved",
    "preapproved",
    "loan offer",
    "loan upto",
    "loan up to",
    "get loan",
    "get a loan",
    "eligible for",
    "eligibility",
    "check your",
    "check limit",
    "credit limit",
    "credit line",
    "pay later",
    "paylater",
    "apply now",
    "avail now",
    "claim now",
)
_ACTIVE_TX_VERBS_RE = re.compile(
    r"\b(?:debited|credited|paid|sent|received|withdrawn|spent|refunded|refund|cashback|salary|deposited|purchase|transferred|trf)\b",
    re.IGNORECASE,
)


def _is_non_transaction_note(merchant: str, raw_note: str | None) -> bool:
    text = f"{merchant} {raw_note or ''}".lower()
    if any(p in text for p in _PROMO_OR_BALANCE_PHRASES):
        return True
    primary = re.split(
        r"\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal)\b",
        text,
    )[0]
    if raw_note and ("bal" in text or "balance" in text) and not _ACTIVE_TX_VERBS_RE.search(primary):
        return True
    return False


def _infer_payment_mode(
    source: str,
    explicit_mode: str | None,
    payee_vpa: str | None = None,
    raw_note: str | None = None,
) -> str:
    note_lower = f"{payee_vpa or ''} {raw_note or ''}".lower()
    if explicit_mode in {"upi", "cash", "card", "bank"}:
        if explicit_mode == "bank" and (payee_vpa or "upi" in note_lower or "@" in note_lower):
            return "upi"
        return explicit_mode
    src = source.strip().lower()
    if src in {"upi_notification", "notification"} or payee_vpa or "upi" in note_lower or "@" in note_lower:
        return "upi"
    if src in {"sms", "statement"}:
        return "bank"
    return "upi"


def _resolve_display_merchant(
    merchant: str,
    payee_vpa: str | None,
    raw_note: str | None,
    tx_type: str,
) -> str:
    clean = merchant.strip()
    generic_names = {"bank credit", "upi payment", "bank entry", "clearing", ""}
    if clean.lower() not in generic_names:
        return clean

    if raw_note:
        stripped = re.sub(r"^\[[^\]]+\]\s*", "", raw_note).strip()
        extracted, _, _ = extract_narration_details(stripped)
        if extracted and extracted.lower() not in generic_names and len(extracted) >= 2:
            return extracted

    if payee_vpa and "@" in payee_vpa:
        handle = re.sub(r"[._-]+", " ", payee_vpa.split("@", 1)[0])
        handle = re.sub(r"\d+$", "", handle).strip()
        if len(handle) >= 2:
            return handle.title()

    if tx_type == "income":
        lower_note = (raw_note or "").lower()
        if "salary" in lower_note:
            return "Salary Credit"
        if "refund" in lower_note:
            return "Merchant Refund"
        if "cashback" in lower_note:
            return "Cashback Credit"

    return clean or ("Bank Credit" if tx_type == "income" else "UPI Payment")


def _to_tx_out(
    tx: Transaction,
    budget_alert: CategoryAlertTriggeredOut | None = None,
) -> TransactionOut:
    return TransactionOut(
        id=str(tx.id),
        amount=float(tx.amount),
        merchant=tx.merchant,
        payee_vpa=tx.payee_vpa,
        category=tx.category,
        tx_type=tx.tx_type or "expense",
        payment_mode=tx.payment_mode or "upi",
        note=tx.note,
        is_fixed_bill=bool(tx.is_fixed_bill),
        spread_months=max(1, int(tx.spread_months or 1)),
        source=tx.source,
        utr_ref=tx.utr_ref,
        occurred_at=tx.occurred_at,
        budget_alert=budget_alert,
    )


def _is_personal_expense(tx: Transaction, cat_flags: dict[str, bool]) -> bool:
    if (tx.tx_type or "expense") != "expense":
        return False
    if bool(tx.is_fixed_bill):
        return False
    return cat_flags.get(tx.category, True)


def _is_moved_or_transfer(tx: Transaction, cat_flags: dict[str, bool]) -> bool:
    t_type = tx.tx_type or "expense"
    if t_type == "moved":
        return True
    if t_type == "expense" and (bool(tx.is_fixed_bill) or not cat_flags.get(tx.category, True)):
        return True
    return False


def _effective_expense_amount(tx: Transaction) -> float:
    div = max(1, int(tx.spread_months or 1))
    return float(tx.amount) / div


def _build_timeline_buckets(
    mode: str,
    granularity: str,
    year: int | None,
    month: int | None,
    tz_offset_minutes: int,
    earliest_local_dt: datetime | None = None,
) -> tuple[list[tuple[datetime, datetime, str]], dict[str, str], int | None]:
    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))
    local_now = utcnow().astimezone(tz)
    today = local_now.replace(hour=0, minute=0, second=0, microsecond=0)

    buckets: list[tuple[datetime, datetime, str]] = []

    if mode == "this_week":
        week_start = today - timedelta(days=today.weekday())
        for i in range(7):
            s = week_start + timedelta(days=i)
            buckets.append((s, s + timedelta(days=1), _WEEKDAYS[s.weekday()]))
        return (
            buckets,
            {
                "window_label": "This Week",
                "unit": "day",
                "current_label": "Today",
                "previous_label": "yesterday",
            },
            7,
        )

    if mode == "this_month":
        return _build_timeline_buckets(
            mode="month",
            granularity=granularity,
            year=today.year,
            month=today.month,
            tz_offset_minutes=tz_offset_minutes,
            earliest_local_dt=earliest_local_dt,
        )

    if mode == "last_month":
        prev_anchor = today.replace(day=1) - timedelta(days=1)
        return _build_timeline_buckets(
            mode="month",
            granularity=granularity,
            year=prev_anchor.year,
            month=prev_anchor.month,
            tz_offset_minutes=tz_offset_minutes,
            earliest_local_dt=earliest_local_dt,
        )

    if mode == "month":
        target_year = year or today.year
        target_month = month or today.month
        target_month = max(1, min(12, target_month))
        days_in_month = calendar.monthrange(target_year, target_month)[1]
        month_start = today.replace(year=target_year, month=target_month, day=1)
        next_y = target_year + (1 if target_month == 12 else 0)
        next_m = 1 if target_month == 12 else target_month + 1
        month_end = month_start.replace(year=next_y, month=next_m, day=1)

        cursor = month_start
        while cursor < month_end:
            seg_end = min(cursor + timedelta(days=7), month_end)
            last_day = (seg_end - timedelta(days=1)).day
            label = f"{cursor.day}-{last_day}" if cursor.day != last_day else f"{cursor.day}"
            buckets.append((cursor, seg_end, label))
            cursor = seg_end

        m_name = _MONTHS[target_month - 1]
        meta = {
            "window_label": f"{m_name} {target_year}",
            "unit": "week",
            "current_label": "Last week",
            "previous_label": "prior week",
        }
        return buckets, meta, days_in_month

    if mode == "year":
        target_year = year or today.year
        for m in range(1, 13):
            start = today.replace(year=target_year, month=m, day=1)
            next_y = target_year + (1 if m == 12 else 0)
            next_m = 1 if m == 12 else m + 1
            end = start.replace(year=next_y, month=next_m, day=1)
            buckets.append((start, end, _MONTHS[m - 1]))
        days_in_year = 366 if calendar.isleap(target_year) else 365
        meta = {
            "window_label": f"Year {target_year}",
            "unit": "month",
            "current_label": "Dec",
            "previous_label": "Nov",
        }
        return buckets, meta, days_in_year

    if mode == "all":
        start_anchor = (
            earliest_local_dt.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
            if earliest_local_dt
            else today.replace(day=1)
        )
        end_anchor = today.replace(day=1)
        if start_anchor > end_anchor:
            start_anchor = end_anchor
        cursor = start_anchor
        while cursor <= end_anchor:
            next_y = cursor.year + (1 if cursor.month == 12 else 0)
            next_m = 1 if cursor.month == 12 else cursor.month + 1
            nxt = cursor.replace(year=next_y, month=next_m, day=1)
            yr_short = str(cursor.year)[2:]
            buckets.append((cursor, nxt, f"{_MONTHS[cursor.month - 1]} '{yr_short}"))
            cursor = nxt
        if len(buckets) > 18:
            buckets = buckets[-18:]
        total_days = max(1, (buckets[-1][1] - buckets[0][0]).days)
        meta = {
            "window_label": "All Time",
            "unit": "month",
            "current_label": "This month",
            "previous_label": "last month",
        }
        return buckets, meta, total_days

    if granularity == "daily":
        for i in range(7):
            start = today - timedelta(days=(6 - i))
            end = start + timedelta(days=1)
            buckets.append((start, end, _WEEKDAYS[start.weekday()]))
        meta = {
            "window_label": "Last 7 days",
            "unit": "day",
            "current_label": "Today",
            "previous_label": "yesterday",
        }
        return buckets, meta, 1
    if granularity == "monthly":
        for i in range(6):
            offset = 5 - i
            yr = today.year
            mo = today.month - offset
            while mo <= 0:
                mo += 12
                yr -= 1
            start = today.replace(year=yr, month=mo, day=1)
            next_y = yr + (1 if mo == 12 else 0)
            next_m = 1 if mo == 12 else mo + 1
            end = start.replace(year=next_y, month=next_m, day=1)
            buckets.append((start, end, _MONTHS[start.month - 1]))
        days_in_mo = calendar.monthrange(today.year, today.month)[1]
        meta = {
            "window_label": "Last 6 months",
            "unit": "month",
            "current_label": "This month",
            "previous_label": "last month",
        }
        return buckets, meta, days_in_mo

    this_week = today - timedelta(days=today.weekday())
    for i in range(6):
        start = this_week - timedelta(days=7 * (5 - i))
        end = start + timedelta(days=7)
        label = f"{start.day} {_MONTHS[start.month - 1]}"
        buckets.append((start, end, label))
    meta = {
        "window_label": "Last 6 weeks",
        "unit": "week",
        "current_label": "This week",
        "previous_label": "last week",
    }
    return buckets, meta, 7


def _rank_items(
    txs: Sequence[Transaction],
    key_fn: Callable[[Transaction], str],
    window_total: float,
    amount_fn: Callable[[Transaction], float] | None = None,
) -> list[RankedSpendOut]:
    totals: dict[str, float] = defaultdict(float)
    counts: dict[str, int] = defaultdict(int)
    get_amt = amount_fn or (lambda t: float(t.amount))
    for tx in txs:
        k = key_fn(tx)
        amt = get_amt(tx)
        totals[k] += amt
        counts[k] += 1

    ranked = sorted(totals.items(), key=lambda kv: kv[1], reverse=True)
    out: list[RankedSpendOut] = []
    for k, amt in ranked:
        cnt = counts[k]
        share = round((amt / window_total) * 100) if window_total > 0 else 0
        out.append(
            RankedSpendOut(
                key=k,
                amount=round(amt, 2),
                count=cnt,
                avg_amount=round(amt / cnt, 2) if cnt > 0 else 0.0,
                share_pct=share,
            )
        )
    return out


async def _evaluate_category_budget_alert(
    session: AsyncSession,
    user_id: uuid.UUID,
    category: str,
    occurred_utc: datetime,
) -> CategoryAlertTriggeredOut | None:
    budget = await session.scalar(
        select(CategoryBudget).where(
            CategoryBudget.user_id == user_id,
            CategoryBudget.category == category,
        )
    )
    if budget is None:
        return None

    tz_ist = timezone(timedelta(minutes=330))
    local_dt = as_utc(occurred_utc).astimezone(tz_ist)
    month_start = local_dt.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    next_y = month_start.year + (1 if month_start.month == 12 else 0)
    next_m = 1 if month_start.month == 12 else month_start.month + 1
    month_end = month_start.replace(year=next_y, month=next_m, day=1)

    rows = (
        await session.scalars(
            select(Transaction).where(
                Transaction.user_id == user_id,
                Transaction.category == category,
                Transaction.tx_type == "expense",
                Transaction.is_fixed_bill.is_(False),
                Transaction.occurred_at >= month_start.astimezone(timezone.utc),
                Transaction.occurred_at < month_end.astimezone(timezone.utc),
            )
        )
    ).all()

    spent = round(sum(_effective_expense_amount(r) for r in rows), 2)
    limit_val = float(budget.monthly_limit)
    if limit_val <= 0:
        return None

    used_pct = round((spent / limit_val) * 100)
    if used_pct < budget.alert_pct:
        return None

    return CategoryAlertTriggeredOut(
        category=category,
        monthly_limit=limit_val,
        spent_this_month=spent,
        used_pct=used_pct,
        is_exceeded=spent > limit_val,
    )


# ---------------------------------------------------------------------------
# Passbook Endpoint
# ---------------------------------------------------------------------------


@router.get("/passbook", response_model=PassbookOut)
async def get_passbook(
    flow: str = Query(default="all", pattern="^(all|expense|income|moved)$"),
    timeline: str = Query(
        default="this_month",
        pattern="^(this_week|this_month|last_month|month|year|all)$",
    ),
    year: int | None = Query(default=None, ge=2000, le=2100),
    month: int | None = Query(default=None, ge=1, le=12),
    payment_mode: str | None = Query(default=None, pattern="^(upi|cash|card|bank)$"),
    q: str | None = Query(default=None, max_length=80),
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    all_user_rows = (
        await session.scalars(
            select(Transaction)
            .where(Transaction.user_id == user.id)
            .order_by(Transaction.occurred_at.desc())
        )
    ).all()

    earliest_dt = (
        as_utc(all_user_rows[-1].occurred_at).astimezone(tz)
        if all_user_rows
        else None
    )

    buckets, meta, _ = _build_timeline_buckets(
        mode=timeline,
        granularity="weekly",
        year=year,
        month=month,
        tz_offset_minutes=tz_offset_minutes,
        earliest_local_dt=earliest_dt,
    )
    win_start_utc = buckets[0][0].astimezone(timezone.utc)
    win_end_utc = buckets[-1][1].astimezone(timezone.utc)

    in_window = [
        r
        for r in all_user_rows
        if win_start_utc <= as_utc(r.occurred_at) < win_end_utc
    ]

    if payment_mode:
        in_window = [
            r for r in in_window if (r.payment_mode or "upi") == payment_mode
        ]

    search = (q or "").strip().lower()
    if search:
        in_window = [
            r
            for r in in_window
            if search in r.merchant.lower()
            or search in r.category.lower()
            or (r.note and search in r.note.lower())
            or (r.payee_vpa and search in r.payee_vpa.lower())
        ]

    spending_total = 0.0
    income_total = 0.0
    moved_total = 0.0
    filtered_rows: list[Transaction] = []

    for r in in_window:
        t_type = r.tx_type or "expense"
        amt = float(r.amount)

        if t_type == "income":
            income_total += amt
            matches_flow = flow in {"all", "income"}
        elif t_type == "moved" or not cat_flags.get(r.category, True):
            moved_total += amt
            matches_flow = flow in {"all", "moved"}
        else:
            spending_total += amt
            matches_flow = flow in {"all", "expense"}

        if matches_flow:
            filtered_rows.append(r)

    return PassbookOut(
        window_label=meta["window_label"],
        flow=flow,
        spending_total=round(spending_total, 2),
        income_total=round(income_total, 2),
        moved_total=round(moved_total, 2),
        net_flow=round(income_total - spending_total, 2),
        total_count=len(filtered_rows),
        transactions=[_to_tx_out(r) for r in filtered_rows],
    )


# ---------------------------------------------------------------------------
# Bank Statement Import (Async Progress Preview + Confirm)
# ---------------------------------------------------------------------------

_IMPORT_JOBS: dict[str, dict[str, Any]] = {}
_BACKGROUND_TASKS: set[asyncio.Task[None]] = set()
_IMPORT_JOB_TTL_SECONDS = 600.0

def _prune_old_import_jobs() -> None:
    cutoff = time.monotonic() - _IMPORT_JOB_TTL_SECONDS
    stale = []
    for k, v in _IMPORT_JOBS.items():
        created_at = v.get("created_at", 0)
        if isinstance(created_at, (int, float, str)) and float(created_at) < cutoff:
            stale.append(k)
    for k in stale:
        _IMPORT_JOBS.pop(k, None)
def _build_statement_preview_in_memory(
    *,
    filename: str,
    detected_fmt: str,
    parsed_rows,
    allowed_cats: set[str],
    builtin_map: dict[str, str],
    rules_by_key: dict[str, MerchantRule],
    existing_utrs: set[str],
    existing_fingerprints: set[tuple],
    existing_amount_date_type: set[tuple],
    on_row_progress: Callable[[int, int], None] | None = None,
) -> StatementPreviewOut:
    preview_rows: list[StatementRowPreviewOut] = []
    new_count = 0
    dup_count = 0
    total_new_amount = Decimal("0.00")
    total_rows = len(parsed_rows)
    fallback_other = builtin_map.get("Other", "Other")

    for idx, row in enumerate(parsed_rows):
        norm_payee = normalize_payee(row.merchant)
        norm_vpa = normalize_vpa(row.payee_vpa)
        keys = build_rule_keys(norm_payee, norm_vpa)
        searchable = f"{norm_payee} {norm_vpa or ''} {row.raw_narration.lower()}".strip()

        matched_rule = next((rules_by_key[k] for k in keys if k in rules_by_key), None)

        if row.tx_type == "income":
            resolved_tx_type = "income"
            cat = classify_income_label(searchable)
        elif row.tx_type == "moved" or any(kw in searchable for kw in _ATM_OR_SELF_KEYWORDS):
            resolved_tx_type = "moved"
            cat = builtin_map.get("Friends & Family", "Friends & Family")
        else:
            resolved_tx_type = "expense"
            if matched_rule and matched_rule.category in allowed_cats:
                cat = matched_rule.category
            else:
                cat = fallback_other
                for cat_name, kws in _KEYWORD_MAP:
                    if any(kw in searchable for kw in kws):
                        cat = builtin_map.get(cat_name, cat_name)
                        break

        fp = (row.occurred_date, row.amount, norm_payee, resolved_tx_type)
        amt_date_fp = (row.occurred_date, row.amount, resolved_tx_type)
        is_dup = bool(
            (row.utr_ref and row.utr_ref in existing_utrs)
            or (fp in existing_fingerprints)
            or (amt_date_fp in existing_amount_date_type)
        )

        if is_dup:
            dup_count += 1
        else:
            new_count += 1
            if resolved_tx_type == "expense":
                total_new_amount += row.amount
            if row.utr_ref:
                existing_utrs.add(row.utr_ref)
            existing_fingerprints.add(fp)
            existing_amount_date_type.add(amt_date_fp)

        preview_rows.append(
            StatementRowPreviewOut(
                row_index=idx,
                occurred_date=row.occurred_date.isoformat(),
                amount=float(row.amount),
                merchant=row.merchant,
                payee_vpa=norm_vpa,
                utr_ref=row.utr_ref,
                tx_type=resolved_tx_type,
                suggested_category=cat,
                is_duplicate=is_dup,
                raw_narration=row.raw_narration,
            )
        )

        if on_row_progress is not None and (idx % 25 == 0 or idx + 1 == total_rows):
            on_row_progress(idx + 1, total_rows)

    return StatementPreviewOut(
        file_name=filename,
        detected_format=detected_fmt,
        total_rows_parsed=len(preview_rows),
        new_count=new_count,
        duplicate_count=dup_count,
        total_new_amount=float(total_new_amount),
        rows=preview_rows,
    )


async def _load_import_context(
    session: AsyncSession, user_id: uuid.UUID, tz_offset_minutes: int
):
    cat_flags, builtin_map = await get_user_category_state(session, user_id)
    allowed_cats = set(cat_flags.keys())

    existing = (
        await session.scalars(select(Transaction).where(Transaction.user_id == user_id))
    ).all()
    rules = (
        await session.scalars(select(MerchantRule).where(MerchantRule.user_id == user_id))
    ).all()
    rules_by_key = {r.match_key: r for r in rules}

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    existing_utrs = {t.utr_ref for t in existing if t.utr_ref}
    existing_fingerprints = {
        (
            as_utc(t.occurred_at).astimezone(tz).date(),
            Decimal(str(t.amount)).quantize(Decimal("0.01")),
            t.normalized_payee,
            t.tx_type or "expense",
        )
        for t in existing
    }
    existing_amount_date_type = {
        (
            as_utc(t.occurred_at).astimezone(tz).date(),
            Decimal(str(t.amount)).quantize(Decimal("0.01")),
            t.tx_type or "expense",
        )
        for t in existing
    }
    return (
        allowed_cats,
        builtin_map,
        rules_by_key,
        existing_utrs,
        existing_fingerprints,
        existing_amount_date_type,
    )


@router.post("/import/preview/start")
async def start_bank_statement_preview(
    file: UploadFile = File(...),
    password: str | None = Form(default=None),
    tz_offset_minutes: int = Form(default=330),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    _prune_old_import_jobs()
    raw_bytes = await file.read()
    if not raw_bytes:
        raise ApiError(422, "EMPTY_FILE", "The uploaded statement file is empty.")
    if len(raw_bytes) > 15 * 1024 * 1024:
        raise ApiError(413, "FILE_TOO_LARGE", "Statement file must be under 15 MB.")

    filename = file.filename or "statement.pdf"
    total_pages = 0
    if filename.lower().strip().endswith(".pdf"):
        total_pages = await asyncio.to_thread(
            verify_pdf_access, raw_bytes, password=password
        )

    # Preload DB state now while request session is open (zero DB calls in background task)
    (
        allowed_cats,
        builtin_map,
        rules_by_key,
        existing_utrs,
        existing_fingerprints,
        existing_amount_date_type,
    ) = await _load_import_context(session, user.id, tz_offset_minutes)

    job_id = uuid.uuid4().hex
    job: dict[str, Any]  = {
        "user_id": user.id,
        "created_at": time.monotonic(),
        "status": "running",
        "label": "Reading statement...",
        "done": 0,
        "total": total_pages,
        "pct": 5,
        "found": 0,
        "result": None,
        "error": None,
    }
    _IMPORT_JOBS[job_id] = job

    def _run_job() -> None:
        try:
            def _on_page(done: int, total: int, label: str) -> None:
                job["label"] = label
                job["done"] = done
                job["total"] = total
                job["pct"] = 5 + int((done / max(1, total)) * 75)

            detected_fmt, parsed_rows = parse_bank_statement(
                filename, raw_bytes, password=password, progress_cb=_on_page
            )
            if not parsed_rows:
                raise ApiError(
                    422,
                    "NO_DEBITS_FOUND",
                    "No transactions were found in this file. Make sure it is a bank account statement.",
                )

            job["label"] = "Categorizing transactions"
            job["found"] = len(parsed_rows)
            job["done"] = 0
            job["total"] = len(parsed_rows)
            job["pct"] = 82

            def _on_row(done: int, total: int) -> None:
                job["done"] = done
                job["total"] = total
                job["pct"] = 82 + int((done / max(1, total)) * 17)

            preview = _build_statement_preview_in_memory(
                filename=filename,
                detected_fmt=detected_fmt,
                parsed_rows=parsed_rows,
                allowed_cats=allowed_cats,
                builtin_map=builtin_map,
                rules_by_key=rules_by_key,
                existing_utrs=existing_utrs,
                existing_fingerprints=existing_fingerprints,
                existing_amount_date_type=existing_amount_date_type,
                on_row_progress=_on_row,
            )
            job["result"] = preview.model_dump(mode="json")
            job["pct"] = 100
            job["status"] = "done"
        except ApiError as exc:
            job["error"] = (exc.status_code, exc.code, exc.message)
            job["status"] = "error"
        except Exception:
            job["error"] = (
                422,
                "PDF_PARSE_FAILED",
                "Could not read this statement. Try downloading the CSV/Excel version from netbanking.",
            )
            job["status"] = "error"

    task = asyncio.create_task(asyncio.to_thread(_run_job))
    _BACKGROUND_TASKS.add(task)
    task.add_done_callback(_BACKGROUND_TASKS.discard)
    return {"job_id": job_id, "total_pages": total_pages}


@router.get("/import/preview/status/{job_id}")
async def get_bank_statement_preview_status(
    job_id: str,
    user: User = Depends(current_user),
):
    job = _IMPORT_JOBS.get(job_id)
    if job is None or job.get("user_id") != user.id:
        raise ApiError(
            404,
            "IMPORT_JOB_NOT_FOUND",
            "Statement scan session expired. Please try again.",
        )

    status = str(job["status"])
    if status == "error":
        _IMPORT_JOBS.pop(job_id, None)
        status_code, code, message = job["error"]  # type: ignore[misc]
        raise ApiError(int(status_code), str(code), str(message))

    if status == "done":
        result = job["result"]
        _IMPORT_JOBS.pop(job_id, None)
        return {
            "status": "done",
            "label": "Done",
            "done": job["total"],
            "total": job["total"],
            "pct": 100,
            "found": job["found"],
            "result": result,
        }

    return {
        "status": "running",
        "label": job["label"],
        "done": job["done"],
        "total": job["total"],
        "pct": job["pct"],
        "found": job["found"],
        "result": None,
    }


@router.post("/import/preview", response_model=StatementPreviewOut)
async def preview_bank_statement(
    file: UploadFile = File(...),
    password: str | None = Form(default=None),
    tz_offset_minutes: int = Form(default=330),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    raw_bytes = await file.read()
    if not raw_bytes:
        raise ApiError(422, "EMPTY_FILE", "The uploaded statement file is empty.")
    if len(raw_bytes) > 15 * 1024 * 1024:
        raise ApiError(413, "FILE_TOO_LARGE", "Statement file must be under 15 MB.")

    filename = file.filename or "statement.pdf"
    detected_fmt, parsed_rows = await asyncio.to_thread(
        parse_bank_statement, filename, raw_bytes, password=password
    )
    if not parsed_rows:
        raise ApiError(
            422,
            "NO_DEBITS_FOUND",
            "No transactions were found in this file. Make sure it is a bank account statement.",
        )

    (
        allowed_cats,
        builtin_map,
        rules_by_key,
        existing_utrs,
        existing_fingerprints,
        existing_amount_date_type,
    ) = await _load_import_context(session, user.id, tz_offset_minutes)

    return _build_statement_preview_in_memory(
        filename=filename,
        detected_fmt=detected_fmt,
        parsed_rows=parsed_rows,
        allowed_cats=allowed_cats,
        builtin_map=builtin_map,
        rules_by_key=rules_by_key,
        existing_utrs=existing_utrs,
        existing_fingerprints=existing_fingerprints,
        existing_amount_date_type=existing_amount_date_type,
    )



@router.post("/import/confirm", response_model=StatementConfirmOut, status_code=201)
async def confirm_bank_statement_import(
    body: StatementConfirmIn,
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    if not body.rows:
        return StatementConfirmOut(
            imported_count=0,
            skipped_duplicates=0,
            total_imported_amount=0.0,
        )

    # One import at a time per user. The lock is released automatically when
    # this request's transaction ends (commit / rollback).
    lock_key = user.id.int & 0x7FFFFFFFFFFFFFFF
    got_lock = await session.scalar(select(func.pg_try_advisory_xact_lock(lock_key)))
    if not got_lock:
        raise ApiError(
            409,
            "IMPORT_IN_PROGRESS",
            "Your previous import is still being saved. Please wait a moment and "
            "check your Passbook before trying again.",
        )

    # Give this request more room than the default statement timeout.
    await session.execute(text("SET LOCAL statement_timeout = '120s'"))

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    base_cats = set(cat_flags.keys())
    allowed_cats = base_cats | _INCOME_CATEGORIES
    fallback_other = builtin_map.get("Other", "Other")

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    # Only the columns we need (not full ORM objects).
    existing_rows = (
        await session.execute(
            select(
                Transaction.utr_ref,
                Transaction.occurred_at,
                Transaction.amount,
                Transaction.normalized_payee,
                Transaction.tx_type,
            ).where(Transaction.user_id == user.id)
        )
    ).all()

    existing_utrs: set[str] = {r.utr_ref for r in existing_rows if r.utr_ref}
    existing_fingerprints: set[tuple] = set()
    existing_amount_date_type: set[tuple] = set()
    for r in existing_rows:
        d = as_utc(r.occurred_at).astimezone(tz).date()
        a = Decimal(str(r.amount)).quantize(Decimal("0.01"))
        t = r.tx_type or "expense"
        existing_fingerprints.add((d, a, r.normalized_payee, t))
        existing_amount_date_type.add((d, a, t))

    rules = (
        await session.scalars(
            select(MerchantRule).where(MerchantRule.user_id == user.id)
        )
    ).all()
    rules_by_key = {r.match_key: r for r in rules}

    rows_to_insert: list[dict[str, object]] = []
    rules_to_save: dict[str, tuple[str, str | None, str]] = {}
    skipped_duplicates = 0
    total_imported = Decimal("0.00")
    now = utcnow()

    for row in body.rows:
        try:
            tx_date = date.fromisoformat(row.occurred_date)
        except ValueError:
            continue

        amt = row.amount.quantize(Decimal("0.01"))
        norm_payee = normalize_payee(row.merchant)
        norm_vpa = normalize_vpa(row.payee_vpa)
        clean_utr = row.utr_ref.strip() if row.utr_ref and row.utr_ref.strip() else None
        row_type = row.tx_type

        fp = (tx_date, amt, norm_payee, row_type)
        amt_date_fp = (tx_date, amt, row_type)
        if (
            (clean_utr and clean_utr in existing_utrs)
            or (fp in existing_fingerprints)
            or (amt_date_fp in existing_amount_date_type)
        ):
            skipped_duplicates += 1
            continue

        # Saved "fixed bill / spread months" preferences, from the preloaded rules.
        saved_fixed = False
        saved_spread = 1
        for k in build_rule_keys(norm_payee, norm_vpa):
            rule = rules_by_key.get(k)
            if rule is not None:
                saved_fixed = bool(rule.is_fixed_bill)
                saved_spread = max(1, int(rule.spread_months or 1))
                break

        if row.category in allowed_cats:
            category = row.category
        elif row_type == "income":
            category = classify_income_label(
                f"{norm_payee} {(row.raw_narration or '').lower()}"
            )
        elif row_type == "moved":
            category = builtin_map.get("Friends & Family", "Friends & Family")
        else:
            category = fallback_other

        local_dt = datetime(
            tx_date.year, tx_date.month, tx_date.day, 12, 0, 0, tzinfo=tz
        )
        occurred_utc = local_dt.astimezone(timezone.utc)

        resolved_mode = _infer_payment_mode(
            "statement", None, payee_vpa=norm_vpa, raw_note=row.raw_narration
        )

        rows_to_insert.append(
            {
                "id": uuid.uuid4(),
                "user_id": user.id,
                "amount": amt,
                "merchant": row.merchant.strip(),
                "normalized_payee": norm_payee,
                "payee_vpa": norm_vpa,
                "category": category,
                "tx_type": row_type,
                "payment_mode": resolved_mode,
                "note": None,
                "is_fixed_bill": saved_fixed,
                "spread_months": saved_spread,
                "source": "statement",
                "utr_ref": clean_utr,
                "raw_note": row.raw_narration,
                "occurred_at": occurred_utc,
                "created_at": now,
            }
        )

        if row.remember_category and row_type == "expense" and category != fallback_other:
            rules_to_save[norm_payee] = (norm_payee, norm_vpa, category)

        if clean_utr:
            existing_utrs.add(clean_utr)
        existing_fingerprints.add(fp)
        existing_amount_date_type.add(amt_date_fp)
        if row_type == "expense":
            total_imported += amt

    # One INSERT per 200 rows instead of one per row.
    for i in range(0, len(rows_to_insert), 200):
        await session.execute(
            pg_insert(Transaction).values(rows_to_insert[i : i + 200])
        )

    # Save each remembered merchant rule once (not once per row).
    for norm_payee, norm_vpa, category in rules_to_save.values():
        await save_merchant_rule(
            session,
            user.id,
            norm_payee,
            norm_vpa,
            category,
            allowed_categories=base_cats,
        )

    await session.commit()

    return StatementConfirmOut(
        imported_count=len(rows_to_insert),
        skipped_duplicates=skipped_duplicates,
        total_imported_amount=float(total_imported),
    )

# ---------------------------------------------------------------------------
# Summary & Analytics Endpoints
# ---------------------------------------------------------------------------


@router.get("/summary", response_model=SummaryOut)
async def get_spending_summary(
    mode: str = Query(
        default="recent",
        pattern="^(recent|this_week|this_month|last_month|month|year|all)$",
    ),
    granularity: str = Query(default="weekly", pattern="^(daily|weekly|monthly)$"),
    year: int | None = Query(default=None, ge=2000, le=2100),
    month: int | None = Query(default=None, ge=1, le=12),
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    all_user_rows = (
        await session.scalars(
            select(Transaction)
            .where(Transaction.user_id == user.id)
            .order_by(Transaction.occurred_at.desc())
        )
    ).all()

    earliest_dt = (
        as_utc(all_user_rows[-1].occurred_at).astimezone(tz)
        if all_user_rows
        else None
    )

    buckets, meta, budget_days = _build_timeline_buckets(
        mode=mode,
        granularity=granularity,
        year=year,
        month=month,
        tz_offset_minutes=tz_offset_minutes,
        earliest_local_dt=earliest_dt,
    )
    win_start_utc = buckets[0][0].astimezone(timezone.utc)
    win_end_utc = buckets[-1][1].astimezone(timezone.utc)

    in_window = [
        r
        for r in all_user_rows
        if win_start_utc <= as_utc(r.occurred_at) < win_end_utc
    ]

    expense_rows = [r for r in in_window if _is_personal_expense(r, cat_flags)]
    non_expense_rows = [r for r in in_window if _is_moved_or_transfer(r, cat_flags)]

    profile = await session.scalar(
        select(UserProfile).where(UserProfile.user_id == user.id)
    )
    daily_limit = (
        float(profile.daily_limit)
        if profile and profile.daily_limit is not None
        else None
    )

    period_budget: float | None = None
    if daily_limit is not None and daily_limit > 0 and budget_days is not None and mode == "recent":
        period_budget = round(daily_limit * budget_days, 2)

    bucket_amounts = [0.0] * len(buckets)
    bucket_counts = [0] * len(buckets)
    weekday_total = 0.0
    weekend_total = 0.0

    for tx in expense_rows:
        local_dt = as_utc(tx.occurred_at).astimezone(tz)
        amt = _effective_expense_amount(tx)
        if local_dt.weekday() >= 5:
            weekend_total += amt
        else:
            weekday_total += amt

        for idx, (b_start, b_end, _) in enumerate(buckets):
            if b_start <= local_dt < b_end:
                bucket_amounts[idx] += amt
                bucket_counts[idx] += 1
                break

    total_spent = round(sum(bucket_amounts), 2)
    tx_count = len(expense_rows)
    non_expense_total = round(sum(float(r.amount) for r in non_expense_rows), 2)
    non_expense_count = len(non_expense_rows)
    total_outflow = round(total_spent + non_expense_total, 2)

    avg_per_bucket = round(total_spent / len(buckets), 2) if buckets else 0.0
    current_spent = round(bucket_amounts[-1], 2)
    previous_spent = round(bucket_amounts[-2], 2) if len(bucket_amounts) >= 2 else 0.0

    change_pct: int | None = None
    if mode == "recent" and previous_spent > 0:
        change_pct = round(((current_spent - previous_spent) / previous_spent) * 100)

    total_days = max(1, (buckets[-1][1] - buckets[0][0]).days)
    weekend_days = sum(
        1
        for d in range(total_days)
        if (buckets[0][0] + timedelta(days=d)).weekday() >= 5
    )
    weekday_days = max(1, total_days - weekend_days)
    weekend_days = max(1, weekend_days)

    src_totals: dict[str, float] = defaultdict(float)
    src_counts: dict[str, int] = defaultdict(int)
    for tx in expense_rows:
        label = _SOURCE_LABELS.get(tx.source, "Other")
        src_totals[label] += _effective_expense_amount(tx)
        src_counts[label] += 1

    by_source = [
        SourceBreakdownOut(
            source=label.lower().replace(" ", "_"),
            label=label,
            amount=round(amt, 2),
            count=src_counts[label],
            share_pct=round((amt / total_spent) * 100) if total_spent > 0 else 0,
        )
        for label, amt in sorted(src_totals.items(), key=lambda kv: kv[1], reverse=True)
    ]

    return SummaryOut(
        granularity=granularity,
        window_label=meta["window_label"],
        unit=meta["unit"],
        current_label=meta["current_label"],
        previous_label=meta["previous_label"],
        total_spent=total_spent,
        tx_count=tx_count,
        avg_per_bucket=avg_per_bucket,
        current_bucket_spent=current_spent,
        previous_bucket_spent=previous_spent,
        change_pct=change_pct,
        daily_limit=daily_limit,
        period_budget=period_budget,
        weekday_avg=round(weekday_total / weekday_days, 2),
        weekend_avg=round(weekend_total / weekend_days, 2),
        non_expense_total=non_expense_total,
        non_expense_count=non_expense_count,
        total_outflow=total_outflow,
        buckets=[
            BucketPointOut(
                label=buckets[i][2],
                amount=round(bucket_amounts[i], 2),
                count=bucket_counts[i],
            )
            for i in range(len(buckets))
        ],
        by_category=_rank_items(
            expense_rows, lambda t: t.category, total_spent, amount_fn=_effective_expense_amount
        ),
        by_merchant=_rank_items(
            expense_rows, lambda t: t.merchant, total_spent, amount_fn=_effective_expense_amount
        ),
        by_non_expense_category=_rank_items(
            non_expense_rows, lambda t: t.category, non_expense_total
        ),
        by_non_expense_merchant=_rank_items(
            non_expense_rows, lambda t: t.merchant, non_expense_total
        ),
        by_source=by_source,
    )


@router.get("/summary/category/{category}", response_model=CategorySummaryOut)
async def get_category_summary(
    category: str,
    mode: str = Query(
        default="recent",
        pattern="^(recent|this_week|this_month|last_month|month|year|all)$",
    ),
    granularity: str = Query(default="weekly", pattern="^(daily|weekly|monthly)$"),
    year: int | None = Query(default=None, ge=2000, le=2100),
    month: int | None = Query(default=None, ge=1, le=12),
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    is_expense_cat = cat_flags.get(category, True)

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    all_user_rows = (
        await session.scalars(
            select(Transaction)
            .where(Transaction.user_id == user.id)
            .order_by(Transaction.occurred_at.desc())
        )
    ).all()

    earliest_dt = (
        as_utc(all_user_rows[-1].occurred_at).astimezone(tz)
        if all_user_rows
        else None
    )

    buckets, meta, _ = _build_timeline_buckets(
        mode=mode,
        granularity=granularity,
        year=year,
        month=month,
        tz_offset_minutes=tz_offset_minutes,
        earliest_local_dt=earliest_dt,
    )
    win_start_utc = buckets[0][0].astimezone(timezone.utc)
    win_end_utc = buckets[-1][1].astimezone(timezone.utc)

    in_window = [
        r
        for r in all_user_rows
        if win_start_utc <= as_utc(r.occurred_at) < win_end_utc
    ]

    peer_rows = (
        [r for r in in_window if _is_personal_expense(r, cat_flags)]
        if is_expense_cat
        else [r for r in in_window if _is_moved_or_transfer(r, cat_flags)]
    )
    peer_total = round(sum(float(r.amount) for r in peer_rows), 2)

    cat_rows = [
        r
        for r in in_window
        if r.category == category and (r.tx_type or "expense") != "income"
    ]
    cat_total = round(sum(float(r.amount) for r in cat_rows), 2)

    bucket_amounts = [0.0] * len(buckets)
    bucket_counts = [0] * len(buckets)
    merchant_series_map: dict[str, list[float]] = defaultdict(
        lambda: [0.0] * len(buckets)
    )

    for tx in cat_rows:
        local_dt = as_utc(tx.occurred_at).astimezone(tz)
        amt = float(tx.amount)
        for idx, (b_start, b_end, _) in enumerate(buckets):
            if b_start <= local_dt < b_end:
                bucket_amounts[idx] += amt
                bucket_counts[idx] += 1
                merchant_series_map[tx.merchant][idx] += amt
                break

    merchants = _rank_items(cat_rows, lambda t: t.merchant, cat_total)
    rounded_series = {
        m.key: [round(v, 2) for v in merchant_series_map[m.key]]
        for m in merchants
    }

    return CategorySummaryOut(
        category=category,
        counts_as_expense=is_expense_cat,
        granularity=granularity,
        window_label=meta["window_label"],
        unit=meta["unit"],
        category_total=cat_total,
        overall_total=peer_total,
        share_of_overall_pct=(
            round((cat_total / peer_total) * 100) if peer_total > 0 else 0
        ),
        tx_count=len(cat_rows),
        avg_per_tx=round(cat_total / len(cat_rows), 2) if cat_rows else 0.0,
        buckets=[
            BucketPointOut(
                label=buckets[i][2],
                amount=round(bucket_amounts[i], 2),
                count=bucket_counts[i],
            )
            for i in range(len(buckets))
        ],
        merchants=merchants,
        merchant_series=rounded_series,
        transactions=[_to_tx_out(r) for r in cat_rows],
    )


# ---------------------------------------------------------------------------
# Standard Transaction CRUD, Batch SMS Import & Date-Range Delete
# ---------------------------------------------------------------------------


@router.get("", response_model=list[TransactionOut])
async def list_transactions(
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    rows = (
        await session.scalars(
            select(Transaction)
            .where(Transaction.user_id == user.id)
            .order_by(Transaction.occurred_at.desc())
        )
    ).all()
    return [_to_tx_out(r) for r in rows]


@router.post("/batch", response_model=BatchImportOut, status_code=201)
async def create_transactions_batch(
    items: list[TransactionIn],
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    if not items:
        return BatchImportOut(imported_count=0, skipped_duplicates=0)

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    base_cats = set(cat_flags.keys())
    allowed_cats = base_cats | _INCOME_CATEGORIES

    existing = (
        await session.scalars(
            select(Transaction).where(Transaction.user_id == user.id)
        )
    ).all()

    rules = (
        await session.scalars(
            select(MerchantRule).where(MerchantRule.user_id == user.id)
        )
    ).all()
    rules_by_key = {r.match_key: r for r in rules}

    existing_utrs = {t.utr_ref for t in existing if t.utr_ref}
    existing_fps = {
        (
            as_utc(t.occurred_at).replace(second=0, microsecond=0),
            Decimal(str(t.amount)).quantize(Decimal("0.01")),
            t.tx_type or "expense",
        )
        for t in existing
    }

    rows_to_insert: list[dict[str, object]] = []
    skipped = 0
    now = utcnow()

    for body in items:
        if _is_non_transaction_note(body.merchant, body.raw_note):
            skipped += 1
            continue

        occurred = as_utc(body.occurred_at) if body.occurred_at else now
        clean_utr = body.utr_ref.strip() if body.utr_ref and body.utr_ref.strip() else None
        amt = body.amount.quantize(Decimal("0.01"))

        inferred_type = body.tx_type
        hint = f"{body.merchant} {body.raw_note or ''} {body.note or ''}".lower()
        if inferred_type == "expense" and any(k in hint for k in _CREDIT_HINT_KEYWORDS):
            inferred_type = "income"

        display_merchant = _resolve_display_merchant(
            body.merchant, body.payee_vpa, body.raw_note, inferred_type
        )
        norm_payee = normalize_payee(display_merchant)
        norm_vpa = normalize_vpa(body.payee_vpa)
        keys = build_rule_keys(norm_payee, norm_vpa)
        searchable = f"{norm_payee} {norm_vpa or ''} {(body.raw_note or body.note or '').lower()}".strip()

        saved_fixed = False
        saved_spread = 1
        matched_rule: MerchantRule | None = None
        for k in keys:
            if k in rules_by_key:
                matched_rule = rules_by_key[k]
                saved_fixed = bool(matched_rule.is_fixed_bill)
                saved_spread = max(1, int(matched_rule.spread_months or 1))
                break

        if inferred_type == "income":
            resolved_type = "income"
            auto_cat = classify_income_label(searchable)
        elif inferred_type == "moved" or any(kw in searchable for kw in _ATM_OR_SELF_KEYWORDS):
            resolved_type = "moved"
            auto_cat = builtin_map.get("Friends & Family", "Friends & Family")
        else:
            resolved_type = "expense"
            if matched_rule and matched_rule.category in base_cats:
                auto_cat = matched_rule.category
            else:
                auto_cat = builtin_map.get("Other", "Other")
                for cat_name, kws in _KEYWORD_MAP:
                    if any(kw in searchable for kw in kws):
                        auto_cat = builtin_map.get(cat_name, cat_name)
                        break

        fp = (occurred.replace(second=0, microsecond=0), amt, resolved_type)
        if (clean_utr and clean_utr in existing_utrs) or (fp in existing_fps):
            skipped += 1
            continue

        eff_fixed = body.is_fixed_bill if body.is_fixed_bill is not None else saved_fixed
        eff_spread = (
            max(1, min(24, body.spread_months))
            if body.spread_months is not None
            else saved_spread
        )
        final_cat = body.category if body.category in allowed_cats else auto_cat
        resolved_mode = _infer_payment_mode(
            body.source, body.payment_mode, payee_vpa=norm_vpa, raw_note=body.raw_note
        )

        rows_to_insert.append(
            {
                "id": uuid.uuid4(),
                "user_id": user.id,
                "amount": amt,
                "merchant": display_merchant,
                "normalized_payee": norm_payee,
                "payee_vpa": norm_vpa,
                "category": final_cat,
                "tx_type": resolved_type,
                "payment_mode": resolved_mode,
                "note": body.note.strip() if body.note and body.note.strip() else None,
                "is_fixed_bill": eff_fixed,
                "spread_months": eff_spread,
                "source": body.source.strip() or "sms",
                "utr_ref": clean_utr,
                "raw_note": body.raw_note,
                "occurred_at": occurred,
                "created_at": now,
            }
        )
        if clean_utr:
            existing_utrs.add(clean_utr)
        existing_fps.add(fp)

    for i in range(0, len(rows_to_insert), 200):
        await session.execute(pg_insert(Transaction).values(rows_to_insert[i : i + 200]))

    await session.commit()
    return BatchImportOut(imported_count=len(rows_to_insert), skipped_duplicates=skipped)


@router.post("", response_model=TransactionOut, status_code=201)
async def create_transaction(
    body: TransactionIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    if _is_non_transaction_note(body.merchant, body.raw_note):
        raise ApiError(422, "PROMO_OR_BALANCE_SMS", "Ignored promotional or balance-only message.")

    occurred = as_utc(body.occurred_at) if body.occurred_at else utcnow()
    clean_utr = body.utr_ref.strip() if body.utr_ref and body.utr_ref.strip() else None

    if clean_utr:
        existing_utr = await session.scalar(
            select(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.utr_ref == clean_utr,
            )
        )
        if existing_utr is not None:
            return _to_tx_out(existing_utr)

    inferred_type = body.tx_type
    searchable_hint = f"{body.merchant} {body.raw_note or ''} {body.note or ''}".lower()
    if inferred_type == "expense" and any(k in searchable_hint for k in _CREDIT_HINT_KEYWORDS):
        inferred_type = "income"

    display_merchant = _resolve_display_merchant(
        body.merchant, body.payee_vpa, body.raw_note, inferred_type
    )

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    allowed_cats = set(cat_flags.keys()) | _INCOME_CATEGORIES

    auto_cat, norm_payee, norm_vpa, resolved_tx_type = await classify_payee(
        session,
        user.id,
        display_merchant,
        body.payee_vpa,
        allowed_categories=set(cat_flags.keys()),
        builtin_name_map=builtin_map,
        tx_type=inferred_type,
        raw_note=body.raw_note or body.note,
    )

    window_start = occurred - timedelta(hours=6)
    window_end = occurred + timedelta(hours=6)
    existing_dup = await session.scalar(
        select(Transaction).where(
            Transaction.user_id == user.id,
            Transaction.amount == body.amount,
            Transaction.tx_type == resolved_tx_type,
            Transaction.occurred_at >= window_start,
            Transaction.occurred_at <= window_end,
        )
    )
    if existing_dup is not None:
        return _to_tx_out(existing_dup)

    saved_fixed, saved_spread = await lookup_merchant_rule_prefs(
        session, user.id, norm_payee, norm_vpa
    )
    eff_fixed = body.is_fixed_bill if body.is_fixed_bill is not None else saved_fixed
    eff_spread = (
        max(1, min(24, body.spread_months))
        if body.spread_months is not None
        else saved_spread
    )

    final_category = (
        body.category
        if body.category and body.category in allowed_cats
        else auto_cat
    )
    resolved_mode = _infer_payment_mode(
        body.source, body.payment_mode, payee_vpa=norm_vpa, raw_note=body.raw_note
    )
    clean_note = body.note.strip() if body.note and body.note.strip() else None

    tx = Transaction(
        user_id=user.id,
        amount=body.amount,
        merchant=display_merchant,
        normalized_payee=norm_payee,
        payee_vpa=norm_vpa,
        category=final_category,
        tx_type=resolved_tx_type,
        payment_mode=resolved_mode,
        note=clean_note,
        is_fixed_bill=eff_fixed,
        spread_months=eff_spread,
        source=body.source.strip() or "manual",
        utr_ref=clean_utr,
        raw_note=body.raw_note,
        occurred_at=occurred,
    )
    session.add(tx)
    await session.commit()
    await session.refresh(tx)

    alert: CategoryAlertTriggeredOut | None = None
    if tx.tx_type == "expense" and not tx.is_fixed_bill and cat_flags.get(tx.category, True):
        alert = await _evaluate_category_budget_alert(
            session, user.id, tx.category, tx.occurred_at
        )

    return _to_tx_out(tx, budget_alert=alert)


@router.post("/recategorize-merchant", response_model=MerchantRecategorizeOut)
async def recategorize_merchant_transactions(
    body: MerchantRecategorizeIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    allowed_cats = set(cat_flags.keys()) | _INCOME_CATEGORIES

    if body.to_category not in allowed_cats:
        raise ApiError(422, "INVALID_CATEGORY", "Unknown expense category.")

    norm_payee = normalize_payee(body.merchant)
    filters: list[ColumnElement[bool]] = [
        Transaction.user_id == user.id,
        Transaction.normalized_payee == norm_payee,
    ]
    if body.from_category and body.from_category.strip():
        filters.append(Transaction.category == body.from_category.strip())

    matching_rows = (
        await session.scalars(select(Transaction).where(*filters))
    ).all()

    sample_vpa = next((r.payee_vpa for r in matching_rows if r.payee_vpa), None)

    if matching_rows:
        await session.execute(
            update(Transaction)
            .where(*filters)
            .values(category=body.to_category)
        )

    if body.remember_rule and body.to_category in cat_flags:
        await save_merchant_rule(
            session,
            user.id,
            norm_payee,
            sample_vpa,
            body.to_category,
            allowed_categories=set(cat_flags.keys()),
        )

    await session.commit()
    return MerchantRecategorizeOut(updated_count=len(matching_rows))


@router.patch("/{tx_id}", response_model=TransactionOut)
async def update_transaction_category(
    tx_id: uuid.UUID,
    body: TransactionUpdateIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    allowed_cats = set(cat_flags.keys()) | _INCOME_CATEGORIES
    fallback_other = builtin_map.get("Other", "Other")

    tx = await session.scalar(
        select(Transaction).where(
            Transaction.id == tx_id,
            Transaction.user_id == user.id,
        )
    )
    if tx is None:
        raise ApiError(404, "NOT_FOUND", "Transaction not found.")

    if body.category is not None:
        if body.category not in allowed_cats:
            raise ApiError(422, "INVALID_CATEGORY", "Unknown expense category.")
        tx.category = body.category

    if body.tx_type is not None:
        tx.tx_type = body.tx_type

    if body.payment_mode is not None:
        tx.payment_mode = body.payment_mode

    if body.note is not None:
        cleaned = body.note.strip()
        tx.note = cleaned if cleaned else None

    if body.is_fixed_bill is not None:
        tx.is_fixed_bill = body.is_fixed_bill

    if body.spread_months is not None:
        tx.spread_months = max(1, min(24, body.spread_months))

    if (
        body.remember_rule
        and tx.category in cat_flags
        and (tx.tx_type or "expense") == "expense"
    ):
        await save_merchant_rule(
            session,
            user.id,
            tx.normalized_payee,
            tx.payee_vpa,
            tx.category,
            allowed_categories=set(cat_flags.keys()),
            is_fixed_bill=bool(tx.is_fixed_bill),
            spread_months=max(1, int(tx.spread_months or 1)),
        )
        if body.category is not None and body.apply_to_past_other:
            filters: list[ColumnElement[bool]] = [
                Transaction.normalized_payee == tx.normalized_payee
            ]
            if tx.payee_vpa:
                filters.append(Transaction.payee_vpa == tx.payee_vpa)
            await session.execute(
                update(Transaction)
                .where(
                    Transaction.user_id == user.id,
                    Transaction.tx_type == "expense",
                    Transaction.category == fallback_other,
                    or_(*filters),
                )
                .values(category=body.category)
            )

    await session.commit()
    await session.refresh(tx)
    return _to_tx_out(tx)


@router.delete("/by-range", response_model=MerchantRecategorizeOut)
async def delete_transactions_by_date_range(
    start_date: date = Query(...),
    end_date: date = Query(...),
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    if end_date < start_date:
        raise ApiError(422, "INVALID_RANGE", "End date cannot be earlier than start date.")

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    start_local = datetime(start_date.year, start_date.month, start_date.day, 0, 0, 0, tzinfo=tz)
    end_next_day = end_date + timedelta(days=1)
    end_local = datetime(end_next_day.year, end_next_day.month, end_next_day.day, 0, 0, 0, tzinfo=tz)

    start_utc = start_local.astimezone(timezone.utc)
    end_utc = end_local.astimezone(timezone.utc)

    matching_ids = (
        await session.scalars(
            select(Transaction.id).where(
                Transaction.user_id == user.id,
                Transaction.occurred_at >= start_utc,
                Transaction.occurred_at < end_utc,
            )
        )
    ).all()

    if matching_ids:
        await session.execute(
            delete(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.id.in_(matching_ids),
            )
        )
        await session.commit()

    return MerchantRecategorizeOut(updated_count=len(matching_ids))


@router.delete("/{tx_id}", status_code=204)
async def delete_single_transaction(
    tx_id: uuid.UUID,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    tx = await session.scalar(
        select(Transaction).where(
            Transaction.id == tx_id,
            Transaction.user_id == user.id,
        )
    )
    if tx is None:
        raise ApiError(404, "NOT_FOUND", "Transaction not found.")

    await session.delete(tx)
    await session.commit()
    return Response(status_code=204)


@router.delete("/by-category/{category}", status_code=204)
async def delete_transactions_by_category(
    category: str,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    await session.execute(
        delete(Transaction).where(
            Transaction.user_id == user.id,
            Transaction.category == category,
        )
    )
    await session.commit()
    return Response(status_code=204)


@router.delete("", status_code=204)
async def delete_all_transactions(
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    await session.execute(
        delete(Transaction).where(Transaction.user_id == user.id)
    )
    await session.commit()
    return Response(status_code=204)