/** How long the planner may be out of sight before its leave time is now again */
export const AWAY_MS = 3_600_000;

/** The time to leave set in the planner, held while the page is open so that a
 *  look at another tab keeps it. Never stored, and dropped once the planner has
 *  been out of sight for `AWAY_MS`: held for days, it had a later search plan
 *  for a day long out of mind. */
export class HeldLeave {
  private leave: number | null = null;
  private seen = 0;

  /** Unix seconds, or null for now. A time that has passed reads as null: the
   *  service rejects a stale one */
  at(): number | null {
    const now = Date.now();
    if (this.leave !== null && (this.leave * 1000 <= now || now - this.seen >= AWAY_MS)) this.leave = null;
    return this.leave;
  }

  hold(at: number | null) {
    this.leave = at;
    this.seen = Date.now();
  }

  /** The planner goes out of sight */
  left() {
    this.seen = Date.now();
  }
}

export const heldLeave = new HeldLeave();
