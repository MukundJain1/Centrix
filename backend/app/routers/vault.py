import math
import uuid
import calendar
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from sqlalchemy import delete, select, update

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import get_user_category_flags
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import SavingsGoal, Transaction, User, UserProfile, VaultEntry
from ..schemas import (
    SavingsGoalIn,
    SavingsGoalOut,
    SavingsGoalUpdateIn,
    VaultDashboardOut,
    VaultEntryActionOut,
    VaultEntryIn,
    VaultEntryOut,
    VaultEntriesBulkDeleteIn
)
from ..timeutil import utcnow

router = APIRouter(prefix="/v1/vault", tags=["vault"])

def _milestone_for_pct(pct: int) -> int:
    if pct >= 100:
        return 100
    if pct >= 75:
        return 75
    if pct >= 50:
        return 50
    if pct >= 25:
        return 25
    return 0


def _to_goal_out(goal: SavingsGoal, today: date) -> SavingsGoalOut:
    target = float(goal.target_amount)
    saved = float(goal.saved_amount)
    remaining = max(0.0, round(target - saved, 2))
    pct = min(100, round((saved / target) * 100)) if target > 0 else 0

    days_left: int | None = None
    daily_pace: float | None = None
    monthly_pace: float | None = None

    if goal.target_date is not None:
        delta = (goal.target_date - today).days
        days_left = max(0, delta)
        if remaining > 0:
            eff_days = max(1, delta)
            daily_pace = round(remaining / eff_days, 2)
            eff_months = max(1, math.ceil(eff_days / 30))
            monthly_pace = round(remaining / eff_months, 2)
        else:
            daily_pace = 0.0
            monthly_pace = 0.0

    return SavingsGoalOut(
        id=str(goal.id),
        title=goal.title,
        goal_type=goal.goal_type,
        icon_key=goal.icon_key,
        color_hex=goal.color_hex,
        target_amount=round(target, 2),
        saved_amount=round(saved, 2),
        remaining_amount=remaining,
        progress_pct=pct,
        milestone_reached=_milestone_for_pct(pct),
        target_date=goal.target_date,
        days_left=days_left,
        required_daily_pace=daily_pace,
        required_monthly_pace=monthly_pace,
        pin_locked=bool(goal.pin_locked),
        is_primary=bool(goal.is_primary),
    )

def _as_utc(dt: datetime) -> datetime:
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def _clamp_day(year: int, month: int, day: int) -> date:
    while month < 1:
        month += 12
        year -= 1
    while month > 12:
        month -= 12
        year += 1
    last = calendar.monthrange(year, month)[1]
    return date(year, month, min(day, last))


def _cycle_start_date(today: date, payday: int) -> date:
    p = max(1, min(31, payday))
    this_month_payday = _clamp_day(today.year, today.month, p)
    if today >= this_month_payday:
        return this_month_payday
    return _clamp_day(today.year, today.month - 1, p)

@router.get("", response_model=VaultDashboardOut)
async def get_vault_dashboard(
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))
    local_now = utcnow().astimezone(tz)
    today = local_now.date()
    yesterday = today - timedelta(days=1)

    today_start_utc = local_now.replace(
        hour=0, minute=0, second=0, microsecond=0
    ).astimezone(timezone.utc)
    yesterday_start_utc = today_start_utc - timedelta(days=1)
    tomorrow_start_utc = today_start_utc + timedelta(days=1)
    month_start = today.replace(day=1)

    profile = await session.scalar(
        select(UserProfile).where(UserProfile.user_id == user.id)
    )
    daily_limit = (
        float(profile.daily_limit)
        if profile and profile.daily_limit is not None
        else None
    )
    payday = int(getattr(profile, "payday", None) or 1)
    cycle_start = _cycle_start_date(today, payday)
    agg_start = min(month_start, cycle_start, yesterday)

    goals = (
        await session.scalars(
            select(SavingsGoal)
            .where(SavingsGoal.user_id == user.id)
            .order_by(SavingsGoal.is_primary.desc(), SavingsGoal.created_at.asc())
        )
    ).all()
    goal_title_by_id = {g.id: g.title for g in goals}

    # Latest 40 for display in the ledger
    entries = (
        await session.scalars(
            select(VaultEntry)
            .where(VaultEntry.user_id == user.id)
            .order_by(VaultEntry.created_at.desc())
            .limit(40)
        )
    ).all()

    # Exact period totals (not truncated at 40)
    period_entries = (
        await session.scalars(
            select(VaultEntry).where(
                VaultEntry.user_id == user.id,
                VaultEntry.occurred_date >= agg_start,
            )
        )
    ).all()

    saved_this_month = 0.0
    today_already_locked = 0.0
    yesterday_already_locked = 0.0
    cycle_surplus_locked_gross = 0.0
    cycle_withdrawals = 0.0

    for e in period_entries:
        amt = float(e.amount)
        signed = -amt if e.entry_type == "withdraw" else amt
        if e.occurred_date >= month_start:
            saved_this_month += signed
        if e.entry_type == "surplus_lock":
            if e.occurred_date == today:
                today_already_locked += amt
            elif e.occurred_date == yesterday:
                yesterday_already_locked += amt
            if e.occurred_date >= cycle_start:
                cycle_surplus_locked_gross += amt
        elif e.entry_type == "withdraw" and e.occurred_date >= cycle_start:
            cycle_withdrawals += amt


    cat_flags = await get_user_category_flags(session, user.id)
    two_day_txs = (
        await session.scalars(
            select(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.tx_type == "expense",
                Transaction.is_fixed_bill.is_(False),
                Transaction.occurred_at >= yesterday_start_utc,
                Transaction.occurred_at < tomorrow_start_utc,
            )
        )
    ).all()

    today_spent = 0.0
    yesterday_spent = 0.0
    for t in two_day_txs:
        if not cat_flags.get(t.category, True):
            continue
        impact = float(t.amount) / max(1, int(t.spread_months or 1))
        if _as_utc(t.occurred_at) >= today_start_utc:
            today_spent += impact
        else:
            yesterday_spent += impact

    today_spent = round(today_spent, 2)
    yesterday_spent = round(yesterday_spent, 2)

    available_surplus = 0.0
    yesterday_available_surplus = 0.0

    created_at = getattr(user, "created_at", None)
    user_existed_yesterday = (
        _as_utc(created_at).astimezone(tz).date() <= yesterday
        if created_at is not None
        else True
    )

    if daily_limit is not None and daily_limit > 0:
        available_surplus = max(
            0.0, round(daily_limit - today_spent - today_already_locked, 2)
        )
        if user_existed_yesterday or yesterday_spent > 0 or yesterday_already_locked > 0:
            yesterday_available_surplus = max(
                0.0,
                round(daily_limit - yesterday_spent - yesterday_already_locked, 2),
            )

    total_vault_saved = round(sum(float(g.saved_amount) for g in goals), 2)
    cycle_surplus_locked = round(
        min(
            total_vault_saved,
            max(0.0, cycle_surplus_locked_gross - cycle_withdrawals),
        ),
        2,
    )

    recent_out = [
        VaultEntryOut(
            id=str(e.id),
            goal_id=str(e.goal_id),
            goal_title=goal_title_by_id.get(e.goal_id, "Goal"),
            entry_type=e.entry_type,
            amount=float(e.amount),
            note=e.note,
            occurred_date=e.occurred_date,
            created_at=e.created_at,
        )
        for e in entries
    ]

    return VaultDashboardOut(
        total_vault_saved=total_vault_saved,
        saved_this_month=round(saved_this_month, 2),
        today_daily_limit=daily_limit,
        today_spent=today_spent,
        today_available_surplus=available_surplus,
        today_already_locked=round(today_already_locked, 2),
        yesterday_date=yesterday,
        yesterday_spent=yesterday_spent,
        yesterday_available_surplus=yesterday_available_surplus,
        yesterday_already_locked=round(yesterday_already_locked, 2),
        cycle_surplus_locked=round(cycle_surplus_locked, 2),
        goals=[_to_goal_out(g, today) for g in goals],
        recent_entries=recent_out,
    )


@router.post("/goals", response_model=SavingsGoalOut, status_code=201)
async def create_savings_goal(
    body: SavingsGoalIn,
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    clean_title = " ".join(body.title.strip().split())[:60]
    if not clean_title:
        raise ApiError(422, "INVALID_TITLE", "Goal title cannot be empty.")

    existing_count = len(
        (
            await session.scalars(
                select(SavingsGoal.id).where(SavingsGoal.user_id == user.id)
            )
        ).all()
    )
    make_primary = body.is_primary or (existing_count == 0)

    if make_primary:
        await session.execute(
            update(SavingsGoal)
            .where(SavingsGoal.user_id == user.id)
            .values(is_primary=False)
        )

    goal = SavingsGoal(
        user_id=user.id,
        title=clean_title,
        goal_type=body.goal_type,
        icon_key=body.icon_key.strip() or "savings",
        color_hex=body.color_hex.strip() or "#22D0B4",
        target_amount=body.target_amount,
        saved_amount=Decimal("0"),
        target_date=body.target_date,
        pin_locked=body.pin_locked,
        is_primary=make_primary,
    )
    session.add(goal)
    await session.commit()
    await session.refresh(goal)

    offset_mins = max(-720, min(840, tz_offset_minutes))
    today = utcnow().astimezone(timezone(timedelta(minutes=offset_mins))).date()
    return _to_goal_out(goal, today)


@router.patch("/goals/{goal_id}", response_model=SavingsGoalOut)
async def update_savings_goal(
    goal_id: uuid.UUID,
    body: SavingsGoalUpdateIn,
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    goal = await session.scalar(
        select(SavingsGoal).where(
            SavingsGoal.id == goal_id,
            SavingsGoal.user_id == user.id,
        )
    )
    if goal is None:
        raise ApiError(404, "NOT_FOUND", "Savings goal not found.")

    if body.title is not None:
        cleaned = " ".join(body.title.strip().split())[:60]
        if not cleaned:
            raise ApiError(422, "INVALID_TITLE", "Goal title cannot be empty.")
        goal.title = cleaned
    if body.icon_key is not None and body.icon_key.strip():
        goal.icon_key = body.icon_key.strip()
    if body.color_hex is not None and body.color_hex.strip():
        goal.color_hex = body.color_hex.strip()
    if body.target_amount is not None:
        goal.target_amount = body.target_amount
    if body.target_date is not None:
        goal.target_date = body.target_date
    if body.pin_locked is not None:
        goal.pin_locked = body.pin_locked
    if body.is_primary is True:
        await session.execute(
            update(SavingsGoal)
            .where(SavingsGoal.user_id == user.id)
            .values(is_primary=False)
        )
        goal.is_primary = True

    await session.commit()
    await session.refresh(goal)

    offset_mins = max(-720, min(840, tz_offset_minutes))
    today = utcnow().astimezone(timezone(timedelta(minutes=offset_mins))).date()
    return _to_goal_out(goal, today)


@router.delete("/goals/{goal_id}", status_code=204)
async def delete_savings_goal(
    goal_id: uuid.UUID,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    goal = await session.scalar(
        select(SavingsGoal).where(
            SavingsGoal.id == goal_id,
            SavingsGoal.user_id == user.id,
        )
    )
    if goal is None:
        raise ApiError(404, "NOT_FOUND", "Savings goal not found.")

    await session.delete(goal)
    await session.commit()
    return Response(status_code=204)


@router.post("/goals/{goal_id}/entries", response_model=VaultEntryActionOut, status_code=201)
async def record_vault_entry(
    goal_id: uuid.UUID,
    body: VaultEntryIn,
    tz_offset_minutes: int = Query(default=330, ge=-720, le=840),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    goal = await session.scalar(
        select(SavingsGoal).where(
            SavingsGoal.id == goal_id,
            SavingsGoal.user_id == user.id,
        )
    )
    if goal is None:
        raise ApiError(404, "NOT_FOUND", "Savings goal not found.")

    offset_mins = max(-720, min(840, tz_offset_minutes))
    tz = timezone(timedelta(minutes=offset_mins))
    today = utcnow().astimezone(tz).date()
    entry_date = body.occurred_date or today

    old_pct = (
        min(100, round((float(goal.saved_amount) / float(goal.target_amount)) * 100))
        if float(goal.target_amount) > 0
        else 0
    )
    old_milestone = _milestone_for_pct(old_pct)

    current_saved = Decimal(str(goal.saved_amount))
    delta = body.amount.quantize(Decimal("0.01"))

    if body.entry_type == "surplus_lock":
        profile = await session.scalar(
            select(UserProfile).where(UserProfile.user_id == user.id)
        )
        daily_limit = (
            float(profile.daily_limit)
            if profile and profile.daily_limit is not None
            else 0.0
        )
        if daily_limit <= 0:
            raise ApiError(
                422,
                "NO_DAILY_LIMIT",
                "Set a daily limit before sweeping surplus.",
            )

        day_start_local = datetime(
            entry_date.year, entry_date.month, entry_date.day, 0, 0, 0, tzinfo=tz
        )
        day_start_utc = day_start_local.astimezone(timezone.utc)
        day_end_utc = (day_start_local + timedelta(days=1)).astimezone(timezone.utc)

        cat_flags = await get_user_category_flags(session, user.id)
        day_txs = (
            await session.scalars(
                select(Transaction).where(
                    Transaction.user_id == user.id,
                    Transaction.tx_type == "expense",
                    Transaction.is_fixed_bill.is_(False),
                    Transaction.occurred_at >= day_start_utc,
                    Transaction.occurred_at < day_end_utc,
                )
            )
        ).all()
        day_spent = sum(
            float(t.amount) / max(1, int(t.spread_months or 1))
            for t in day_txs
            if cat_flags.get(t.category, True)
        )
        day_locked_rows = (
            await session.scalars(
                select(VaultEntry.amount).where(
                    VaultEntry.user_id == user.id,
                    VaultEntry.entry_type == "surplus_lock",
                    VaultEntry.occurred_date == entry_date,
                )
            )
        ).all()
        day_already_locked = sum(float(a) for a in day_locked_rows)
        remaining_surplus = max(
            0.0, round(daily_limit - day_spent - day_already_locked, 2)
        )
        if float(delta) > remaining_surplus + 1.0:
            raise ApiError(
                422,
                "SURPLUS_ALREADY_LOCKED",
                "This day's leftover has already been swept into your Vault.",
            )

    if body.entry_type == "withdraw":
        if delta > current_saved:
            raise ApiError(
                422,
                "INSUFFICIENT_VAULT_BALANCE",
                "Withdrawal amount exceeds the saved balance in this goal.",
            )
        goal.saved_amount = current_saved - delta
    else:
        goal.saved_amount = current_saved + delta

    clean_note = body.note.strip() if body.note and body.note.strip() else None

    entry = VaultEntry(
        user_id=user.id,
        goal_id=goal.id,
        entry_type=body.entry_type,
        amount=delta,
        note=clean_note,
        occurred_date=entry_date,
    )
    session.add(entry)
    await session.commit()
    await session.refresh(goal)
    await session.refresh(entry)

    goal_out = _to_goal_out(goal, today)
    unlocked: int | None = None
    if body.entry_type != "withdraw" and goal_out.milestone_reached > old_milestone:
        unlocked = goal_out.milestone_reached

    return VaultEntryActionOut(
        entry=VaultEntryOut(
            id=str(entry.id),
            goal_id=str(entry.goal_id),
            goal_title=goal.title,
            entry_type=entry.entry_type,
            amount=float(entry.amount),
            note=entry.note,
            occurred_date=entry.occurred_date,
            created_at=entry.created_at,
        ),
        goal=goal_out,
        new_milestone_unlocked=unlocked,
    )


@router.delete("/entries/{entry_id}", status_code=204)
async def delete_vault_entry(
    entry_id: uuid.UUID,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    entry = await session.scalar(
        select(VaultEntry).where(
            VaultEntry.id == entry_id,
            VaultEntry.user_id == user.id,
        )
    )
    if entry is None:
        raise ApiError(404, "NOT_FOUND", "Vault entry not found.")

    goal = await session.scalar(
        select(SavingsGoal).where(
            SavingsGoal.id == entry.goal_id,
            SavingsGoal.user_id == user.id,
        )
    )
    if goal is not None:
        current_saved = Decimal(str(goal.saved_amount))
        amt = Decimal(str(entry.amount))
        if entry.entry_type == "withdraw":
            goal.saved_amount = current_saved + amt
        else:
            goal.saved_amount = max(Decimal("0.00"), current_saved - amt)

    await session.delete(entry)
    await session.commit()
    return Response(status_code=204)

@router.post("/entries/bulk-delete")
async def bulk_delete_vault_entries(
    body: VaultEntriesBulkDeleteIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    parsed_ids: list[uuid.UUID] = []
    for raw in body.entry_ids:
        try:
            parsed_ids.append(uuid.UUID(raw))
        except ValueError:
            continue

    if not parsed_ids:
        return {"deleted_count": 0}

    entries = (
        await session.scalars(
            select(VaultEntry).where(
                VaultEntry.user_id == user.id,
                VaultEntry.id.in_(parsed_ids),
            )
        )
    ).all()

    if not entries:
        return {"deleted_count": 0}

    goal_deltas: dict[uuid.UUID, Decimal] = {}
    found_ids: list[uuid.UUID] = []
    for entry in entries:
        found_ids.append(entry.id)
        amt = Decimal(str(entry.amount))
        delta = amt if entry.entry_type == "withdraw" else -amt
        goal_deltas[entry.goal_id] = goal_deltas.get(entry.goal_id, Decimal("0.00")) + delta

    goals = (
        await session.scalars(
            select(SavingsGoal).where(
                SavingsGoal.user_id == user.id,
                SavingsGoal.id.in_(list(goal_deltas.keys())),
            )
        )
    ).all()

    for goal in goals:
        current_saved = Decimal(str(goal.saved_amount))
        goal.saved_amount = max(Decimal("0.00"), current_saved + goal_deltas[goal.id])

    await session.execute(
        delete(VaultEntry).where(
            VaultEntry.user_id == user.id,
            VaultEntry.id.in_(found_ids),
        )
    )
    await session.commit()
    return {"deleted_count": len(found_ids)}
