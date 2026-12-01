import uuid

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..categorizer import BUILTIN_CATEGORIES
from ..db import get_session
from ..deps import current_user
from ..errors import ApiError
from ..models import CategoryBudget, CustomCategory, MerchantRule, Transaction, User
from ..schemas import CategoryItemOut, CustomCategoryIn, CustomCategoryUpdateIn

router = APIRouter(prefix="/v1/categories", tags=["categories"])

_BUILTIN_BY_KEY: dict[str, dict[str, object]] = {
    str(c["name"]): c for c in BUILTIN_CATEGORIES
}


@router.get("", response_model=list[CategoryItemOut])
async def list_categories(
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    rows = (
        await session.scalars(
            select(CustomCategory)
            .where(CustomCategory.user_id == user.id)
            .order_by(CustomCategory.created_at.asc())
        )
    ).all()

    overrides = {r.builtin_key: r for r in rows if r.builtin_key}
    out: list[CategoryItemOut] = []

    for c in BUILTIN_CATEGORIES:
        b_key = str(c["name"])
        ov = overrides.get(b_key)
        if ov is not None:
            out.append(
                CategoryItemOut(
                    id=str(ov.id),
                    builtin_key=b_key,
                    name=ov.name,
                    icon_key=ov.icon_key,
                    color_hex=ov.color_hex,
                    counts_as_expense=bool(ov.counts_as_expense),
                    is_custom=False,
                    is_edited=True,
                )
            )
        else:
            out.append(
                CategoryItemOut(
                    id=None,
                    builtin_key=b_key,
                    name=b_key,
                    icon_key=str(c["icon_key"]),
                    color_hex=str(c["color_hex"]),
                    counts_as_expense=bool(c["counts_as_expense"]),
                    is_custom=False,
                    is_edited=False,
                )
            )

    for row in rows:
        if not row.builtin_key:
            out.append(
                CategoryItemOut(
                    id=str(row.id),
                    builtin_key=None,
                    name=row.name,
                    icon_key=row.icon_key,
                    color_hex=row.color_hex,
                    counts_as_expense=bool(row.counts_as_expense),
                    is_custom=True,
                    is_edited=False,
                )
            )

    return out


async def _ensure_unique_category_name(
    session: AsyncSession,
    user_id: uuid.UUID,
    candidate_name: str,
    exclude_row_id: uuid.UUID | None = None,
    exclude_builtin_key: str | None = None,
) -> None:
    lower = candidate_name.lower()
    rows = (
        await session.scalars(
            select(CustomCategory).where(CustomCategory.user_id == user_id)
        )
    ).all()

    overridden_builtins = {r.builtin_key for r in rows if r.builtin_key}

    for b_key in _BUILTIN_BY_KEY:
        if b_key in overridden_builtins:
            continue
        if exclude_builtin_key and b_key == exclude_builtin_key:
            continue
        if b_key.lower() == lower:
            raise ApiError(409, "DUPLICATE_CATEGORY", f"'{candidate_name}' already exists.")

    for r in rows:
        if exclude_row_id and r.id == exclude_row_id:
            continue
        if r.name.lower() == lower:
            raise ApiError(409, "DUPLICATE_CATEGORY", f"'{candidate_name}' already exists.")


async def _cascade_category_rename(
    session: AsyncSession,
    user_id: uuid.UUID,
    old_name: str,
    new_name: str,
) -> None:
    if old_name == new_name:
        return
    await session.execute(
        update(Transaction)
        .where(
            Transaction.user_id == user_id,
            Transaction.category == old_name,
        )
        .values(category=new_name)
    )
    await session.execute(
        update(MerchantRule)
        .where(
            MerchantRule.user_id == user_id,
            MerchantRule.category == old_name,
        )
        .values(category=new_name)
    )
    await session.execute(
        update(CategoryBudget)
        .where(
            CategoryBudget.user_id == user_id,
            CategoryBudget.category == old_name,
        )
        .values(category=new_name)
    )


@router.post("", response_model=CategoryItemOut, status_code=201)
async def create_custom_category(
    body: CustomCategoryIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    clean_name = " ".join(body.name.strip().split())[:32]
    if not clean_name:
        raise ApiError(422, "INVALID_NAME", "Category name cannot be empty.")

    await _ensure_unique_category_name(session, user.id, clean_name)

    row = CustomCategory(
        user_id=user.id,
        builtin_key=None,
        name=clean_name,
        icon_key=body.icon_key.strip() or "category",
        color_hex=body.color_hex.strip() or "#22D0B4",
        counts_as_expense=body.counts_as_expense,
    )
    session.add(row)
    await session.commit()
    await session.refresh(row)

    return CategoryItemOut(
        id=str(row.id),
        builtin_key=None,
        name=row.name,
        icon_key=row.icon_key,
        color_hex=row.color_hex,
        counts_as_expense=bool(row.counts_as_expense),
        is_custom=True,
        is_edited=False,
    )


@router.put("/builtin/{builtin_key}", response_model=CategoryItemOut)
async def edit_builtin_category(
    builtin_key: str,
    body: CustomCategoryUpdateIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    base = _BUILTIN_BY_KEY.get(builtin_key)
    if base is None:
        raise ApiError(404, "NOT_FOUND", "Predefined category not found.")

    existing = await session.scalar(
        select(CustomCategory).where(
            CustomCategory.user_id == user.id,
            CustomCategory.builtin_key == builtin_key,
        )
    )

    old_active_name = existing.name if existing is not None else builtin_key

    if builtin_key == "Other":
        next_name = "Other"
    elif body.name is not None:
        cleaned = " ".join(body.name.strip().split())[:32]
        if not cleaned:
            raise ApiError(422, "INVALID_NAME", "Category name cannot be empty.")
        next_name = cleaned
    else:
        next_name = old_active_name

    await _ensure_unique_category_name(
        session,
        user.id,
        next_name,
        exclude_row_id=existing.id if existing is not None else None,
        exclude_builtin_key=builtin_key,
    )

    next_icon = (
        body.icon_key.strip()
        if body.icon_key is not None and body.icon_key.strip()
        else (existing.icon_key if existing is not None else str(base["icon_key"]))
    )
    next_color = (
        body.color_hex.strip()
        if body.color_hex is not None and body.color_hex.strip()
        else (existing.color_hex if existing is not None else str(base["color_hex"]))
    )
    next_counts = (
        body.counts_as_expense
        if body.counts_as_expense is not None
        else (
            bool(existing.counts_as_expense)
            if existing is not None
            else bool(base["counts_as_expense"])
        )
    )

    if existing is None:
        existing = CustomCategory(
            user_id=user.id,
            builtin_key=builtin_key,
            name=next_name,
            icon_key=next_icon,
            color_hex=next_color,
            counts_as_expense=next_counts,
        )
        session.add(existing)
    else:
        existing.name = next_name
        existing.icon_key = next_icon
        existing.color_hex = next_color
        existing.counts_as_expense = next_counts

    await _cascade_category_rename(session, user.id, old_active_name, next_name)
    await session.commit()
    await session.refresh(existing)

    return CategoryItemOut(
        id=str(existing.id),
        builtin_key=builtin_key,
        name=existing.name,
        icon_key=existing.icon_key,
        color_hex=existing.color_hex,
        counts_as_expense=bool(existing.counts_as_expense),
        is_custom=False,
        is_edited=True,
    )


@router.delete("/builtin/{builtin_key}/reset", response_model=CategoryItemOut)
async def reset_builtin_category(
    builtin_key: str,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    base = _BUILTIN_BY_KEY.get(builtin_key)
    if base is None:
        raise ApiError(404, "NOT_FOUND", "Predefined category not found.")

    existing = await session.scalar(
        select(CustomCategory).where(
            CustomCategory.user_id == user.id,
            CustomCategory.builtin_key == builtin_key,
        )
    )
    if existing is not None:
        old_name = existing.name
        await _cascade_category_rename(session, user.id, old_name, builtin_key)
        await session.delete(existing)
        await session.commit()

    return CategoryItemOut(
        id=None,
        builtin_key=builtin_key,
        name=builtin_key,
        icon_key=str(base["icon_key"]),
        color_hex=str(base["color_hex"]),
        counts_as_expense=bool(base["counts_as_expense"]),
        is_custom=False,
        is_edited=False,
    )


@router.patch("/{category_id}", response_model=CategoryItemOut)
async def update_custom_category(
    category_id: uuid.UUID,
    body: CustomCategoryUpdateIn,
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    row = await session.scalar(
        select(CustomCategory).where(
            CustomCategory.id == category_id,
            CustomCategory.user_id == user.id,
        )
    )
    if row is None:
        raise ApiError(404, "NOT_FOUND", "Category not found.")

    old_name = row.name

    if body.name is not None:
        if row.builtin_key == "Other":
            raise ApiError(422, "LOCKED_NAME", "The 'Other' fallback category cannot be renamed.")
        cleaned = " ".join(body.name.strip().split())[:32]
        if not cleaned:
            raise ApiError(422, "INVALID_NAME", "Category name cannot be empty.")
        await _ensure_unique_category_name(
            session,
            user.id,
            cleaned,
            exclude_row_id=row.id,
            exclude_builtin_key=row.builtin_key,
        )
        row.name = cleaned

    if body.counts_as_expense is not None:
        row.counts_as_expense = body.counts_as_expense
    if body.icon_key is not None and body.icon_key.strip():
        row.icon_key = body.icon_key.strip()
    if body.color_hex is not None and body.color_hex.strip():
        row.color_hex = body.color_hex.strip()

    await _cascade_category_rename(session, user.id, old_name, row.name)
    await session.commit()
    await session.refresh(row)

    return CategoryItemOut(
        id=str(row.id),
        builtin_key=row.builtin_key,
        name=row.name,
        icon_key=row.icon_key,
        color_hex=row.color_hex,
        counts_as_expense=bool(row.counts_as_expense),
        is_custom=row.builtin_key is None,
        is_edited=row.builtin_key is not None,
    )


@router.delete("/{category_id}", status_code=204)
async def delete_custom_category(
    category_id: uuid.UUID,
    delete_transactions: bool = Query(default=False),
    user: User = Depends(current_user),
    session: AsyncSession = Depends(get_session),
):
    row = await session.scalar(
        select(CustomCategory).where(
            CustomCategory.id == category_id,
            CustomCategory.user_id == user.id,
            CustomCategory.builtin_key.is_(None),
        )
    )
    if row is None:
        raise ApiError(404, "NOT_FOUND", "Custom category not found.")

    cat_name = row.name

    if delete_transactions:
        await session.execute(
            delete(Transaction).where(
                Transaction.user_id == user.id,
                Transaction.category == cat_name,
            )
        )
    else:
        await session.execute(
            update(Transaction)
            .where(
                Transaction.user_id == user.id,
                Transaction.category == cat_name,
            )
            .values(category="Other")
        )

    await session.execute(
        delete(MerchantRule).where(
            MerchantRule.user_id == user.id,
            MerchantRule.category == cat_name,
        )
    )
    await session.execute(
        delete(CategoryBudget).where(
            CategoryBudget.user_id == user.id,
            CategoryBudget.category == cat_name,
        )
    )
    await session.delete(row)
    await session.commit()
    return Response(status_code=204)
