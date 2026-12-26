"""Housekeeping: finish matches nobody came back to and delete rooms nobody joined."""
import asyncio
import logging
import random

from app.core.config import settings
from app.core.metrics import ROOMS_MAINTAINED
from app.core.supabase import supabase_admin
from app.services.game_service import hard_limit_seconds

logger = logging.getLogger(__name__)


def run_once() -> dict:
    result = supabase_admin.rpc(
        "maintain_rooms",
        {
            "p_limit_seconds": hard_limit_seconds(),
            "p_waiting_minutes": settings.WAITING_ROOM_TTL_MINUTES,
        },
    ).execute()
    counts = result.data[0] if isinstance(result.data, list) else result.data
    ROOMS_MAINTAINED.labels("finished").inc(counts["finished_rooms"])
    ROOMS_MAINTAINED.labels("deleted").inc(counts["deleted_rooms"])
    if counts["finished_rooms"] or counts["deleted_rooms"]:
        logger.info(
            "Housekeeping: finished %d matches, deleted %d rooms",
            counts["finished_rooms"], counts["deleted_rooms"],
        )
    return counts


async def run_forever(interval: float) -> None:
    while True:
        # Jitter keeps several API instances from all calling at the same moment.
        await asyncio.sleep(interval * random.uniform(0.8, 1.2))
        try:
            await asyncio.to_thread(run_once)
        except Exception as error:
            logger.warning("Housekeeping failed, will retry: %s", error)
