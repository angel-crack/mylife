"""Spending and income categories, owned per user."""

import uuid
from datetime import UTC, datetime
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from ..auth import CurrentPrincipal
from ..parsers import normalize

router = APIRouter(prefix="/v1/categories", tags=["categories"])

# Semantic tokens the app maps to colors; kept small so every one looks good in both themes.
Color = Literal["blue", "green", "orange", "red", "purple", "pink", "teal", "indigo", "yellow", "mint", "brown", "gray"]
Kind = Literal["expense", "income"]

SUGGESTED: list[tuple[str, str, str, str]] = [
    # name, SF Symbol, color, kind
    ("Food & Dining", "fork.knife", "orange", "expense"),
    ("Groceries", "cart.fill", "green", "expense"),
    ("Transport", "car.fill", "blue", "expense"),
    ("Shopping", "bag.fill", "pink", "expense"),
    ("Bills & Utilities", "doc.text.fill", "yellow", "expense"),
    ("Housing", "house.fill", "brown", "expense"),
    ("Health", "cross.case.fill", "red", "expense"),
    ("Entertainment", "tv.fill", "purple", "expense"),
    ("Travel", "airplane", "teal", "expense"),
    ("Subscriptions", "repeat", "indigo", "expense"),
    ("Transfers", "arrow.left.arrow.right", "gray", "expense"),
    ("Salary", "briefcase.fill", "mint", "income"),
    ("Other income", "plus.circle.fill", "green", "income"),
]


class CategoryIn(BaseModel):
    name: str = Field(min_length=1, max_length=40)
    icon: str = Field(default="tag.fill", min_length=1, max_length=60)
    color: Color = "blue"
    kind: Kind = "expense"


class CategoryPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=40)
    icon: str | None = Field(default=None, min_length=1, max_length=60)
    color: Color | None = None
    kind: Kind | None = None


class CategoryOut(BaseModel):
    id: str
    name: str
    icon: str
    color: str
    kind: str
    createdAt: datetime


def _out(doc: dict) -> CategoryOut:
    return CategoryOut(id=doc["_id"], **{k: doc[k] for k in ("name", "icon", "color", "kind", "createdAt")})


def _name_key(name: str) -> str:
    return normalize(name).lower()


def _new(owner_sub: str, data: CategoryIn) -> dict:
    now = datetime.now(UTC)
    name = data.name.strip()
    return {"_id": str(uuid.uuid4()), "ownerSub": owner_sub, "name": name, "nameKey": _name_key(name), "icon": data.icon,
            "color": data.color, "kind": data.kind, "createdAt": now, "updatedAt": now}


@router.get("", response_model=list[CategoryOut])
async def list_categories(principal: CurrentPrincipal, request: Request) -> list[CategoryOut]:
    cursor = request.app.state.db.categories.find({"ownerSub": principal.sub}).sort([("kind", 1), ("nameKey", 1)])
    return [_out(d) async for d in cursor]


@router.post("", response_model=CategoryOut, status_code=status.HTTP_201_CREATED)
async def create_category(data: CategoryIn, principal: CurrentPrincipal, request: Request) -> CategoryOut:
    doc = _new(principal.sub, data)
    try:
        await request.app.state.db.categories.insert_one(doc)
    except DuplicateKeyError:
        raise HTTPException(status.HTTP_409_CONFLICT, detail=f"A category named “{doc['name']}” already exists") from None
    return _out(doc)


@router.post("/suggested", response_model=list[CategoryOut])
async def add_suggested(principal: CurrentPrincipal, request: Request) -> list[CategoryOut]:
    """Adds the starter set; names that already exist are left alone."""
    db = request.app.state.db
    for name, icon, color, kind in SUGGESTED:
        try:
            await db.categories.insert_one(_new(principal.sub, CategoryIn(name=name, icon=icon, color=color, kind=kind)))
        except DuplicateKeyError:
            pass
    return await list_categories(principal, request)


@router.patch("/{category_id}", response_model=CategoryOut)
async def update_category(category_id: str, patch: CategoryPatch, principal: CurrentPrincipal, request: Request) -> CategoryOut:
    changes = patch.model_dump(exclude_unset=True, exclude_none=True)
    if not changes:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, detail="Nothing to change")
    if "name" in changes:
        changes["name"] = changes["name"].strip()
        changes["nameKey"] = _name_key(changes["name"])
    try:
        doc = await request.app.state.db.categories.find_one_and_update(
            {"_id": category_id, "ownerSub": principal.sub},
            {"$set": {**changes, "updatedAt": datetime.now(UTC)}},
            return_document=ReturnDocument.AFTER,
        )
    except DuplicateKeyError:
        raise HTTPException(status.HTTP_409_CONFLICT, detail="Another category already has that name") from None
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Category not found")
    return _out(doc)


@router.delete("/{category_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_category(category_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes the category, its rules and its budget; its transactions become uncategorized."""
    db = request.app.state.db
    result = await db.categories.delete_one({"_id": category_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Category not found")
    await db.rules.delete_many({"ownerSub": principal.sub, "categoryId": category_id})
    await db.moneyPlans.update_one({"_id": principal.sub}, {"$pull": {"budgets": {"categoryId": category_id}}})
    await db.transactions.update_many(
        {"ownerSub": principal.sub, "categoryId": category_id},
        {"$unset": {"categoryId": "", "ruleId": "", "categorySource": ""}},
    )
    return Response(status_code=status.HTTP_204_NO_CONTENT)
