import uuid
from collections import defaultdict
from datetime import timedelta, timezone

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import get_user_category_flags
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import CategoryBudget, Transaction, User, UserProfile
from ..schemas import (
    CategoryBudgetIn,
    CategoryBudgetOut,
    LimitsOverviewOut,
    UnbudgetedCategorySpendOut,
)
from ..timeutil import as_utc, utcnow

router = APIRouter(prefix="/v1/budgets", tags=["budgets"])

_MONTHS = (
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
)


def _compute_budget_out(
    b: CategoryBudget, spent: float
) -> CategoryBudgetOut:
    limit_val = float(b.monthly_limit)
    remaining = round(limit_val - spent, 2)
    used_pct = round((spent / limit_val) * 100) if limit_val > 0 else 0
    if spent > limit_val:
        status = "exceeded"
    elif used_pct >= b.alert_pct:
        status = "warning"
    else:
        status = "ok"

    return CategoryBudgetOut(
        id=str(b.id),
        category=b.category,
        monthly_limit=round(limit_val, 2),
        alert_pct=b.alert_pct,
        spent_this_month=round(spent, 2),
        remaining=remaining,
        used_pct=used_pct,
        status=status,
    )


@router.get("", response_model=LimitsOverviewOut)
async def get_limits_overview(
    year: int | None = Query(default=None, ge=2000, le=2100),
    month: int | None = Query(default=None, ge=1, le=12),
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))
    local_now = utcnow().astimezone(tz)

    target_year = year or local_now.year
    target_month = month or local_now.month
    month_start = local_now.replace(
        year=target_year, month=target_month, day=1, hour=0, minute=0, second=0, microsecond=0
    )
    next_y = target_year + (1 if target_month == 12 else 0)
    next_m = 1 if target_month == 12 else target_month + 1
    month_end = month_start.replace(year=next_y, month=next_m, day=1)

    cat_flags = await get_user_category_flags(session, user.id)

    tx_rows = (
        await session.scalars(
            select(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.tx_type == "expense",
                Transaction.occurred_at >= month_start.astimezone(timezone.utc),
                Transaction.occurred_at < month_end.astimezone(timezone.utc),
            )
        )
    ).all()

    spent_by_cat: dict[str, float] = defaultdict(float)
    count_by_cat: dict[str, int] = defaultdict(int)
    for tx in tx_rows:
        if not cat_flags.get(tx.category, True):
            continue
        spent_by_cat[tx.category] += float(tx.amount)
        count_by_cat[tx.category] += 1

    budgets = (
        await session.scalars(
            select(CategoryBudget)
            .where(CategoryBudget.user_id == user.id)
            .order_by(CategoryBudget.created_at.asc())
        )
    ).all()

    budgeted_names = {b.category for b in budgets}
    budget_outs = [
        _compute_budget_out(b, spent_by_cat.get(b.category, 0.0))
        for b in budgets
    ]

    unbudgeted = [
        UnbudgetedCategorySpendOut(
            category=cat,
            spent_this_month=round(amt, 2),
            tx_count=count_by_cat[cat],
        )
        for cat, amt in sorted(
            spent_by_cat.items(), key=lambda kv: kv[1], reverse=True
        )
        if cat not in budgeted_names and amt > 0
    ]

    profile = await session.scalar(
        select(UserProfile).where(UserProfile.user_id == user.id)
    )
    daily_limit = (
        float(profile.daily_limit)
        if profile and profile.daily_limit is not None
        else None
    )
    monthly_surplus = (
        float(profile.monthly_surplus)
        if profile and profile.monthly_surplus is not None
        else None
    )

    total_budgeted = round(sum(b.monthly_limit for b in budget_outs), 2)
    total_spent_in_budgeted = round(
        sum(b.spent_this_month for b in budget_outs), 2
    )

    return LimitsOverviewOut(
        month_label=f"{_MONTHS[target_month - 1]} {target_year}",
        daily_limit=daily_limit,
        monthly_surplus=monthly_surplus,
        total_budgeted=total_budgeted,
        total_spent_in_budgeted=total_spent_in_budgeted,
        budgets=budget_outs,
        unbudgeted_with_spend=unbudgeted,
    )


@router.put("", response_model=CategoryBudgetOut)
async def upsert_category_budget(
    body: CategoryBudgetIn,
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    cat_flags = await get_user_category_flags(session, user.id)
    if body.category not in cat_flags:
        raise ApiError(422, "INVALID_CATEGORY", "Unknown category.")

    existing = await session.scalar(
        select(CategoryBudget).where(
            CategoryBudget.user_id == user.id,
            CategoryBudget.category == body.category,
        )
    )
    if existing is None:
        existing = CategoryBudget(
            user_id=user.id,
            category=body.category,
            monthly_limit=body.monthly_limit,
            alert_pct=body.alert_pct,
        )
        session.add(existing)
    else:
        existing.monthly_limit = body.monthly_limit
        existing.alert_pct = body.alert_pct

    await session.commit()
    await session.refresh(existing)

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))
    local_now = utcnow().astimezone(tz)
    month_start = local_now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    next_y = month_start.year + (1 if month_start.month == 12 else 0)
    next_m = 1 if month_start.month == 12 else month_start.month + 1
    month_end = month_start.replace(year=next_y, month=next_m, day=1)

    tx_rows = (
        await session.scalars(
            select(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.category == body.category,
                Transaction.tx_type == "expense",
                Transaction.occurred_at >= month_start.astimezone(timezone.utc),
                Transaction.occurred_at < month_end.astimezone(timezone.utc),
            )
        )
    ).all()
    spent = sum(float(r.amount) for r in tx_rows)

    return _compute_budget_out(existing, spent)


@router.delete("/{budget_id}", status_code=204)
async def delete_category_budget(
    budget_id: uuid.UUID,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    row = await session.scalar(
        select(CategoryBudget).where(
            CategoryBudget.id == budget_id,
            CategoryBudget.user_id == user.id,
        )
    )
    if row is None:
        raise ApiError(404, "NOT_FOUND", "Category budget not found.")

    await session.delete(row)
    await session.commit()
    return Response(status_code=204)
