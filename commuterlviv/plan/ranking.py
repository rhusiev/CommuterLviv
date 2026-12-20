"""Which of the journeys found are offered, and in what order."""
import dataclasses
import math


# s: a way whose first ride leaves at most this much before an option's and
# reaches the door at most this much after it is an option too, though the
# other beats it - whichever comes first. Chosen, not derived
NEAR_TIE = 300.0
# s: a way leaving earlier than that is still a near tie when it reaches the
# door at most SAME_DOOR after the option and leaves at most LONG_TIE before
# it: the earlier bus there at the same time, the option's ride behind it
# should it not come. Both chosen, not derived; LONG_TIE covers the report of
# 2026-12-20, А51 at 09:57 beside Тр38 at 10:02, 15 s apart at the door
SAME_DOOR = 60.0
LONG_TIE = 900.0
# s: with close options asked for, a journey beaten by one at most this much
# sooner at the door, riding no fewer times, is offered too. Chosen, not derived
CLOSE_S = 300.0


def _score(j):
    return j.arr, -j.backup, j.rides, j.walking, j.hurry


def _listed(found):
    """Marks each backup riding exactly what a listed journey rides with that
    journey's place in the list."""
    at = {tuple(leg for leg in j.legs if leg.kind == "ride"): n
          for n, j in enumerate(found)}

    def mark(backs):
        return tuple(dataclasses.replace(b, option=at.get(b.rides, -1))
                     for b in backs)

    return [dataclasses.replace(j, backups=tuple(map(mark, j.backups)))
            for j in found]


def _near(o, boards, arr):
    """Whether a way whose first ride leaves at `boards` and which reaches
    the door at `arr` is a near tie of journey `o`: leaving before its first
    ride by at most NEAR_TIE and arriving at most NEAR_TIE after it, or by at
    most LONG_TIE and arriving at most SAME_DOOR after it. Should `o`'s ride
    be late, it is the one to take."""
    if not boards < o.boards or arr > o.arr + NEAR_TIE:
        return False
    early = o.boards - boards
    return early <= NEAR_TIE or early <= LONG_TIE and arr <= o.arr + SAME_DOOR


def _close(o, j):
    """Whether journey `j`, beaten by `o`, is beaten only narrowly: at the
    door at most CLOSE_S after it, with no more rides."""
    return j.arr <= o.arr + CLOSE_S and j.rides <= o.rides


def _rank(found, keep, walked=None, close=False):
    """Soonest first, keeping every journey no other one beats outright,
    except as a near tie of it (`_near`) or, with `close`, narrowly (`_close`).

    Beaten means another is at least as good on arrival, on changes, on
    seconds spent walking and on backups: a slower journey every ride of
    which has another way behind it survives alongside the fastest hanging on
    one vehicle, which is the whole point of offering more than the fastest.
    Anything not faster than walking the way is dropped, the pure walk itself
    excepted.

    A journey riding a route nothing has been seen on is held back unless it is
    the only way of riding at all: better to be told to walk than to be sent to
    wait for a bus the city is not running. `journeys` searches those routes
    only when nothing else rides.

    A journey resting on the timetable alone never beats one on tracked
    vehicles out of the list, however much sooner it arrives: the timetable is
    the least trusted ground there is, so the best way on tracked vehicles is
    offered within `keep` even when timetable ways fill the list ahead of it.
    """
    ceiling = math.inf if walked is None else walked
    found.sort(key=_score)
    out = []
    for j in found:
        if j.rides and j.arr - j.dep >= ceiling:
            continue
        if any(all(a <= b for a, b in zip(_score(o), _score(j))) and
               not ((o.timetable and not j.timetable) or
                    (j.rides and o.rides and (_near(o, j.tied, j.arr) or
                                             close and _close(o, j))))
               for o in out):
            continue
        out.append(j)
    solid = [j for j in out if j.confidence != "quiet"]
    picked = solid if any(j.rides for j in solid) else out
    if 0 < keep < len(picked):
        # the best way on tracked vehicles is offered even when timetable
        # ways ahead of it fill the kept places
        free = next((j for j in picked if j.rides and not j.timetable), None)
        if free is not None and picked.index(free) >= keep:
            return [*picked[:keep - 1], free]
    return picked[:keep]
