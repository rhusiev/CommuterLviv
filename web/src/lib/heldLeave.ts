/** How long the planner may be out of sight before its leave time is now again */
export const AWAY_MS = 3_600_000;

/** The time to leave set in the planner, held while the page is open so that a
 *  look at another tab keeps it. Never stored, and dropped once the planner has
 *  been out of sight for `AWAY_MS`: held for days, it had a later search plan
 *  for a day long out of mind. */
export class HeldLeave {
  private leave: number | null = null;
  /** When the planner went out of sight; null while it is in sight */
  private leftAt: number | null = null;

  /** Unix seconds, or null for now, for a planner just opened. A time that has
   *  passed reads as null: the service rejects a stale one */
  open(): number | null {
    if (this.back() || (this.leave !== null && this.leave * 1000 <= Date.now())) this.leave = null;
    return this.leave;
  }

  hold(at: number | null) {
    this.leave = at;
  }

  /** The planner goes out of sight */
  left() {
    this.leftAt = Date.now();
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
