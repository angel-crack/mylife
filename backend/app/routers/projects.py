"""Projects: something you save for (a trip, an emergency fund).

The server keeps what you decided; the app works out how much is saved, because
that depends on the budget periods and the transactions.

`setAside` says how much to keep aside each period, from a period on:
{"2026-12": 30000000, "2027-03": 45000000} is $ 300.000 from the period that
starts in December and $ 450.000 from March's. Skipping one period is 0 in it
and the usual amount again in the next.

Transactions with the project's `projectId` are paid with what was set aside,
not with the money of the period.
"""

import uuid
from datetime import UTC, date, datetime
from typing import Annotated

from fastapi import APIRouter, HTTPException, Request, Response, status
from pydantic import BaseModel, Field, StringConstraints

from ..auth import CurrentPrincipal

router = APIRouter(prefix="/v1/projects", tags=["projects"])

Period = Annotated[str, StringConstraints(pattern=r"^\d{4}-(0[1-9]|1[0-2])$")]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]


class Cost(BaseModel):
    """One of the things it will be spent on."""

    name: Name
    amountMinor: int = Field(gt=0)


class ProjectIn(BaseModel):
    name: Name
    targetMinor: int = Field(gt=0)
    # Already saved when the project was created.
    startMinor: int = Field(default=0, ge=0)
    # When you'd like to have it.
    dueDate: date | None = None
    setAside: dict[Period, Annotated[int, Field(ge=0)]] = Field(min_length=1, max_length=240)
    costs: list[Cost] = Field(default_factory=list, max_length=50)
    # The period it was finished in; what was left over goes back to that period.
    endedIn: Period | None = None


class ProjectOut(ProjectIn):
    id: str
    createdAt: datetime


def _out(doc: dict) -> ProjectOut:
    return ProjectOut(id=doc["_id"], **{k: doc[k] for k in ProjectOut.model_fields if k in doc})


@router.get("", response_model=list[ProjectOut])
async def list_projects(principal: CurrentPrincipal, request: Request) -> list[ProjectOut]:
    cursor = request.app.state.db.projects.find({"ownerSub": principal.sub}).sort("createdAt", 1)
    return [_out(d) async for d in cursor]


@router.post("", response_model=ProjectOut, status_code=status.HTTP_201_CREATED)
async def create_project(data: ProjectIn, principal: CurrentPrincipal, request: Request) -> ProjectOut:
    now = datetime.now(UTC)
    doc = {"_id": str(uuid.uuid4()), "ownerSub": principal.sub, **data.model_dump(mode="json"), "createdAt": now, "updatedAt": now}
    await request.app.state.db.projects.insert_one(doc)
    return _out(doc)


@router.put("/{project_id}", response_model=ProjectOut)
async def save_project(project_id: str, data: ProjectIn, principal: CurrentPrincipal, request: Request) -> ProjectOut:
    doc = await request.app.state.db.projects.find_one_and_update(
        {"_id": project_id, "ownerSub": principal.sub},
        {"$set": {**data.model_dump(mode="json"), "updatedAt": datetime.now(UTC)}},
        return_document=True,
    )
    if doc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Project not found")
    return _out(doc)


@router.delete("/{project_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_project(project_id: str, principal: CurrentPrincipal, request: Request) -> Response:
    """Deletes it; its transactions stay and count as ordinary spending again."""
    db = request.app.state.db
    result = await db.projects.delete_one({"_id": project_id, "ownerSub": principal.sub})
    if result.deleted_count == 0:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Project not found")
    await db.transactions.update_many({"ownerSub": principal.sub, "projectId": project_id}, {"$unset": {"projectId": ""}})
    return Response(status_code=status.HTTP_204_NO_CONTENT)
