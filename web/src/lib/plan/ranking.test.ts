import { describe, expect, test } from "vitest";

import { makeJourney, rideLeg, walkLeg, type Journey, type Leg } from "./journey";
import { rank } from "./ranking";

const NOW = 1_791_180_600;

/** From the door: a walk, one ride, a walk to the door. `conf` is the ride's
 * ground; a tracked ride carries its vehicle. */
function way(walkS: number, boards: number, arr: number, conf: Leg["confidence"]): Journey {
  const ride = rideLeg(NOW + boards, NOW + arr - 60, 0, 1, "r");
  const leg: Leg =
    conf === "live" ? { ...ride, live: true, veh: 9, confidence: "live" } : { ...ride, confidence: conf };
  return makeJourney([
    walkLeg(NOW, NOW + walkS, -1, 0),
    leg,
    walkLeg(NOW + arr - 60, NOW + arr, 1, -1),
  ]);
}

describe("ranking timetable ways", () => {
  test("a timetable way does not beat a tracked one out of the list", () => {
    const onTime = way(210, 240, 1620, "schedule");
    const tracked = way(306, 360, 1680, "live");

    expect(rank([onTime, tracked], 8, null, false)).toEqual([onTime, tracked]);
  });

  test("the best tracked way is offered when timetable ways fill the list", () => {
    const ways = [300, 200, 100].map((walk, i) => way(walk, 240 + 60 * i, 1620 + 80 * i, "schedule"));
    const tracked = way(400, 600, 1900, "live");

    expect(rank([...ways, tracked], 2, null, false)).toEqual([ways[0], tracked]);
  });
});
