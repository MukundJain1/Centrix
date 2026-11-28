import uuid
from datetime import timedelta

from fastapi import APIRouter, Depends, Response
from sqlalchemy import delete, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import VALID_CATEGORIES, classify_payee, save_merchant_rule
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import Transaction, User
from ..schemas import TransactionIn, TransactionOut, TransactionUpdateIn
from ..timeutil import as_utc, utcnow

router = APIRouter(prefix="/v1/transactions", tags=["transactions"])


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
    """Ingests a UPI notification, statement row, or manual spend with deduplication."""
    occurred = as_utc(body.occurred_at) if body.occurred_at else utcnow()
    clean_utr = body.utr_ref.strip() if body.utr_ref and body.utr_ref.strip() else None

    # 1. Deduplicate by 12-digit UTR / UPI Ref ID when available
    if clean_utr:
        existing_utr = await session.scalar(
            select(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.utr_ref == clean_utr,
            )
        )
        if existing_utr is not None:
            return _to_tx_out(existing_utr)

    auto_cat, norm_payee, norm_vpa = await classify_payee(
        session, user.id, body.merchant, body.payee_vpa
    )

    # 2. Deduplicate GPay + Bank double notifications within 2 minutes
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
        if body.category and body.category in VALID_CATEGORIES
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


@router.patch("/{tx_id}", response_model=TransactionOut)
async def update_transaction_category(
    tx_id: uuid.UUID,
    body: TransactionUpdateIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    """Recategorizes a spend and optionally remembers this payee forever."""
    if body.category not in VALID_CATEGORIES:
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
        )
        if body.apply_to_past_other:
            filters = [Transaction.normalized_payee == tx.normalized_payee]
            if tx.payee_vpa:
                filters.append(Transaction.payee_vpa == tx.payee_vpa)
            await session.execute(
                update(Transaction)
                .where(
                    Transaction.user_id == user.id,
                    Transaction.category == "Other",
                    or_(*filters),
                )
                .values(category=body.category)
            )

    await session.commit()
    await session.refresh(tx)
    return _to_tx_out(tx)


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