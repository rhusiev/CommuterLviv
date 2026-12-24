import { leaveAt, settled, type Leaving } from "./leave";

/** How long the planner may be out of sight before its leave time is now again */
export const AWAY_MS = 3_600_000;

/** The time to leave set in the planner, held while the page is open so that a
 *  look at another tab keeps it. Never stored, and dropped once the planner has
 *  been out of sight for `AWAY_MS`: held for days, it had a later search plan
 *  for a day long out of mind. */
export class HeldLeave {
  private leave: Leaving = null;
  /** When the planner went out of sight; null while it is in sight */
  private leftAt: number | null = null;

  /** The day and time for a planner just opened; null for now. A time that
   *  has passed reads as null: the service rejects a stale one. A later day
   *  still waiting for its time is kept */
  open(): Leaving {
    const now = new Date(Date.now());
    const passed = this.leave?.time != null && leaveAt(this.leave, now).kind !== "at";
    this.leave = this.back() || passed ? null : settled(this.leave, now);
    return this.leave;
  }

  hold(leave: Leaving) {
    this.leave = leave;
  }

  /** The planner goes out of sight */
  left() {
    this.leftAt = Date.now();
  }

  /** How long the planner has been out of sight, in ms; 0 while in sight */
  gone(): number {
    return this.leftAt === null ? 0 : Date.now() - this.leftAt;
  }

  /** The planner is in sight again: whether it was gone too long for its leave
   *  time to still be meant */
  back(): boolean {
    const left = this.leftAt;
    this.leftAt = null;
    return left !== null && Date.now() - left >= AWAY_MS;
  }
}

export const heldLeave = new HeldLeave();
