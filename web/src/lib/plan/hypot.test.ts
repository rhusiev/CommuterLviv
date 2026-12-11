/** `hypotExact` is correctly rounded, unlike either system hypot in places:
 * V8's `Math.hypot` misses by 1 ulp on real segment projections, and glibc
 * (which `np.hypot` calls) mis-rounds rare near-midpoint inputs. Both cases
 * below were adjudicated with exact rational arithmetic (`S - mid^2`):
 * the expected hex is the correctly rounded one, and NumPy answers the
 * other. Walk geometry only ever needs the correctly rounded value.
 */
import { describe, expect, test } from "vitest";
import { hypotExact } from "./walk";

const buf = new ArrayBuffer(8);
const view = new DataView(buf);

const hex = (f: number): string => {
  view.setFloat64(0, f, true);
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
};

describe("hypotExact", () => {
  test("basics", () => {
    expect(hypotExact(3, 4)).toBe(5);
    expect(hypotExact(0, 5)).toBe(5);
    expect(hypotExact(5, 0)).toBe(5);
    expect(hypotExact(Infinity, 3)).toBe(Infinity);
    expect(hypotExact(3, Infinity)).toBe(Infinity);
    expect(hypotExact(Infinity, NaN)).toBe(Infinity);
    expect(Number.isNaN(hypotExact(NaN, 3))).toBe(true);
    expect(Number.isNaN(hypotExact(0, NaN))).toBe(true);
    expect(hex(hypotExact(1e308, 1e308))).toBe(hex(Math.SQRT2 * 1e308));
  });

  test("rounds a near-midpoint sum down, where glibc rounds up", () => {
    // Exact sqrt sits below the midpoint of the two adjacent doubles.
    expect(hex(hypotExact(-14.842058858829493, -1.846412970546334))).toBe("e9c3863fb6e92d40");
  });

  test("rounds a near-midpoint sum up, where glibc rounds down", () => {
    // Exact sqrt sits above the midpoint of the two adjacent doubles.
    expect(hex(hypotExact(-1.0075814426494998e-159, 1.0345498723468646e-159))).toBe(
      "da92cbb39d4df41e",
    );
  });
});
