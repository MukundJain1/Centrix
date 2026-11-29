import calendar
import uuid
from collections import defaultdict
from collections.abc import Callable, Sequence
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal

from fastapi import APIRouter, Depends, File, Form, Query, Response, UploadFile
from sqlalchemy import ColumnElement, delete, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import (
    classify_payee,
    get_user_category_flags,
    get_user_category_state,
    normalize_payee,
    normalize_vpa,
    save_merchant_rule,
)
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import Transaction, User, UserProfile
from ..schemas import (
    BucketPointOut,
    CategorySummaryOut,
    MerchantRecategorizeIn,
    MerchantRecategorizeOut,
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
from ..statement_parser import parse_bank_statement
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


def _to_tx_out(tx: Transaction) -> TransactionOut:
    return TransactionOut(
        id=str(tx.id),
        amount=float(tx.amount),
        merchant=tx.merchant,
        payee_vpa=tx.payee_vpa,
        category=tx.category,
        source=tx.source,
        utr_ref=tx.utr_ref,
        occurred_at=tx.occurred_at,
    )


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
) -> list[RankedSpendOut]:
    totals: dict[str, float] = defaultdict(float)
    counts: dict[str, int] = defaultdict(int)
    for tx in txs:
        k = key_fn(tx)
        amt = float(tx.amount)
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


# ---------------------------------------------------------------------------
# Bank Statement Import (Preview + Confirm)
# ---------------------------------------------------------------------------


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
    detected_fmt, parsed_rows = parse_bank_statement(
        filename, raw_bytes, password=password
    )
    if not parsed_rows:
        raise ApiError(
            422,
            "NO_DEBITS_FOUND",
            "No debit transactions were found in this file. Make sure it is a bank account statement.",
        )

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    allowed_cats = set(cat_flags.keys())

    existing = (
        await session.scalars(
            select(Transaction).where(Transaction.user_id == user.id)
        )
    ).all()

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    existing_utrs = {t.utr_ref for t in existing if t.utr_ref}
    existing_fingerprints = {
        (
            as_utc(t.occurred_at).astimezone(tz).date(),
            Decimal(str(t.amount)).quantize(Decimal("0.01")),
            t.normalized_payee,
        )
        for t in existing
    }

    preview_rows: list[StatementRowPreviewOut] = []
    new_count = 0
    dup_count = 0
    total_new_amount = Decimal("0.00")

    for idx, row in enumerate(parsed_rows):
        cat, norm_payee, norm_vpa = await classify_payee(
            session,
            user.id,
            row.merchant,
            row.payee_vpa,
            allowed_categories=allowed_cats,
            builtin_name_map=builtin_map,
        )
        fp = (row.occurred_date, row.amount, norm_payee)
        is_dup = bool(
            (row.utr_ref and row.utr_ref in existing_utrs)
            or (fp in existing_fingerprints)
        )

        if is_dup:
            dup_count += 1
        else:
            new_count += 1
            total_new_amount += row.amount
            if row.utr_ref:
                existing_utrs.add(row.utr_ref)
            existing_fingerprints.add(fp)

        preview_rows.append(
            StatementRowPreviewOut(
                row_index=idx,
                occurred_date=row.occurred_date.isoformat(),
                amount=float(row.amount),
                merchant=row.merchant,
                payee_vpa=norm_vpa,
                utr_ref=row.utr_ref,
                suggested_category=cat,
                is_duplicate=is_dup,
                raw_narration=row.raw_narration,
            )
        )

    return StatementPreviewOut(
        file_name=filename,
        detected_format=detected_fmt,
        total_rows_parsed=len(preview_rows),
        new_count=new_count,
        duplicate_count=dup_count,
        total_new_amount=float(total_new_amount),
        rows=preview_rows,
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

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    allowed_cats = set(cat_flags.keys())
    fallback_other = builtin_map.get("Other", "Other")

    existing = (
        await session.scalars(
            select(Transaction).where(Transaction.user_id == user.id)
        )
    ).all()

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))

    existing_utrs = {t.utr_ref for t in existing if t.utr_ref}
    existing_fingerprints = {
        (
            as_utc(t.occurred_at).astimezone(tz).date(),
            Decimal(str(t.amount)).quantize(Decimal("0.01")),
            t.normalized_payee,
        )
        for t in existing
    }

    imported_count = 0
    skipped_duplicates = 0
    total_imported = Decimal("0.00")

    for row in body.rows:
        try:
            tx_date = date.fromisoformat(row.occurred_date)
        except ValueError:
            continue

        amt = row.amount.quantize(Decimal("0.01"))
        norm_payee = normalize_payee(row.merchant)
        norm_vpa = normalize_vpa(row.payee_vpa)
        clean_utr = row.utr_ref.strip() if row.utr_ref and row.utr_ref.strip() else None

        fp = (tx_date, amt, norm_payee)
        if (clean_utr and clean_utr in existing_utrs) or (fp in existing_fingerprints):
            skipped_duplicates += 1
            continue

        category = row.category if row.category in allowed_cats else fallback_other

        local_dt = datetime(
            tx_date.year, tx_date.month, tx_date.day, 12, 0, 0, tzinfo=tz
        )
        occurred_utc = local_dt.astimezone(timezone.utc)

        tx = Transaction(
            user_id=user.id,
            amount=amt,
            merchant=row.merchant.strip(),
            normalized_payee=norm_payee,
            payee_vpa=norm_vpa,
            category=category,
            source="statement",
            utr_ref=clean_utr,
            raw_note=row.raw_narration,
            occurred_at=occurred_utc,
        )
        session.add(tx)

        if row.remember_category and category != fallback_other:
            await save_merchant_rule(
                session,
                user.id,
                norm_payee,
                norm_vpa,
                category,
                allowed_categories=allowed_cats,
            )

        if clean_utr:
            existing_utrs.add(clean_utr)
        existing_fingerprints.add(fp)
        imported_count += 1
        total_imported += amt

    await session.commit()

    return StatementConfirmOut(
        imported_count=imported_count,
        skipped_duplicates=skipped_duplicates,
        total_imported_amount=float(total_imported),
    )


# ---------------------------------------------------------------------------
# Summary & Analytics Endpoints
# ---------------------------------------------------------------------------


@router.get("/summary", response_model=SummaryOut)
async def get_spending_summary(
    mode: str = Query(default="recent", pattern="^(recent|month|year|all)$"),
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

    expense_rows = [
        r for r in in_window if cat_flags.get(r.category, True)
    ]
    non_expense_rows = [
        r for r in in_window if not cat_flags.get(r.category, True)
    ]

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
        amt = float(tx.amount)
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
        src_totals[label] += float(tx.amount)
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
        by_category=_rank_items(expense_rows, lambda t: t.category, total_spent),
        by_merchant=_rank_items(expense_rows, lambda t: t.merchant, total_spent),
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
    mode: str = Query(default="recent", pattern="^(recent|month|year|all)$"),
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

    # Compare share against expenses if this is an expense category,
    # or against total non-expense transfers if this is a transfer category.
    peer_total = round(
        sum(
            float(r.amount)
            for r in in_window
            if cat_flags.get(r.category, True) == is_expense_cat
        ),
        2,
    )
    cat_rows = [r for r in in_window if r.category == category]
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
# Standard Transaction CRUD, Merchant Bulk Recategorize & Category Bulk Clear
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


@router.post("", response_model=TransactionOut, status_code=201)
async def create_transaction(
    body: TransactionIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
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

    cat_flags, builtin_map = await get_user_category_state(session, user.id)
    allowed_cats = set(cat_flags.keys())

    auto_cat, norm_payee, norm_vpa = await classify_payee(
        session,
        user.id,
        body.merchant,
        body.payee_vpa,
        allowed_categories=allowed_cats,
        builtin_name_map=builtin_map,
    )

    window_start = occurred - timedelta(minutes=2)
    window_end = occurred + timedelta(minutes=2)
    existing_dup = await session.scalar(
        select(Transaction).where(
            Transaction.user_id == user.id,
            Transaction.amount == body.amount,
            Transaction.normalized_payee == norm_payee,
            Transaction.occurred_at >= window_start,
            Transaction.occurred_at <= window_end,
        )
    )
    if existing_dup is not None:
        return _to_tx_out(existing_dup)

    final_category = (
        body.category
        if body.category and body.category in allowed_cats
        else auto_cat
    )

    tx = Transaction(
        user_id=user.id,
        amount=body.amount,
        merchant=body.merchant.strip(),
        normalized_payee=norm_payee,
        payee_vpa=norm_vpa,
        category=final_category,
        source=body.source.strip() or "manual",
        utr_ref=clean_utr,
        raw_note=body.raw_note,
        occurred_at=occurred,
    )
    session.add(tx)
    await session.commit()
    await session.refresh(tx)
    return _to_tx_out(tx)


@router.post("/recategorize-merchant", response_model=MerchantRecategorizeOut)
async def recategorize_merchant_transactions(
    body: MerchantRecategorizeIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    allowed_cats = set(cat_flags.keys())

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

    if body.remember_rule:
        await save_merchant_rule(
            session,
            user.id,
            norm_payee,
            sample_vpa,
            body.to_category,
            allowed_categories=allowed_cats,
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
    allowed_cats = set(cat_flags.keys())
    fallback_other = builtin_map.get("Other", "Other")

    if body.category not in allowed_cats:
        raise ApiError(422, "INVALID_CATEGORY", "Unknown expense category.")

    tx = await session.scalar(
        select(Transaction).where(
            Transaction.id == tx_id,
            Transaction.user_id == user.id,
        )
    )
    if tx is None:
        raise ApiError(404, "NOT_FOUND", "Transaction not found.")

    tx.category = body.category

    if body.remember_rule:
        await save_merchant_rule(
            session,
            user.id,
            tx.normalized_payee,
            tx.payee_vpa,
            body.category,
            allowed_categories=allowed_cats,
        )
        if body.apply_to_past_other:
            filters: list[ColumnElement[bool]] = [
                Transaction.normalized_payee == tx.normalized_payee
            ]
            if tx.payee_vpa:
                filters.append(Transaction.payee_vpa == tx.payee_vpa)
            await session.execute(
                update(Transaction)
                .where(
                    Transaction.user_id == user.id,
                    Transaction.category == fallback_other,
                    or_(*filters),
                )
                .values(category=body.category)
            )

    await session.commit()
    await session.refresh(tx)
    return _to_tx_out(tx)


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
