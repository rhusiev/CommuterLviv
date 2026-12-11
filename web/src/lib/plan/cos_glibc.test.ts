import { describe, expect, test } from "vitest";

import { cosGlibc } from "./walk";

const buf = new ArrayBuffer(8);
const view = new DataView(buf);

const hex = (f: number): string => {
  view.setFloat64(0, f, true);
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
};

/** `cosGlibc` bit-for-bit against glibc (what `math.cos` calls): one vector
 * per path the planner walks - the direct polynomial below ~0.8547, the
 * table core above it, the small-angle core near pi/2 - plus the sign,
 * tiny and zero edges. Expected bytes were read off `math.cos` once;
 * the full 480k-vector fuzz that found them is not committed. */
describe("cosGlibc paths", () => {
  const vectors: [number, string][] = [
    // Direct polynomial: the southern edge of the city lives here.
    [0.8552695885050031, "9479c14c13fee43f"],
    [0.8554685971767995, "6deb0a47d8fce43f"],
    [0.5, "507d5b062815ec3f"],
    [-0.5, "507d5b062815ec3f"],
    // Table core.
    [0.863065727784462, "695e52b9b5cde43f"],
    [0.8644176994805063, "82912d1d4ac5e43f"],
    [0.8660830189693, "24840b7ae7bae43f"],
    [-0.8660830189693, "24840b7ae7bae43f"],
    // Small-angle core near pi/2.
    [-1.4722291438040576, "7109307f3e31b93f"],
    [1.5707963267948966, "075c143326a6913c"],
    [2.33, "5e61000aea06e6bf"],
    [-2.33, "5e61000aea06e6bf"],
    // Edges: exact one, signed zero.
    [0.0, "000000000000f03f"],
    [-0.0, "000000000000f03f"],
    [1e-9, "000000000000f03f"],
  ];
  for (const [x, want] of vectors) {
    test(`cos(${x})`, () => {
      expect(hex(cosGlibc(x))).toBe(want);
    });
  }

  test("out of range throws", () => {
    expect(() => cosGlibc(3)).toThrow(/out of range/);
  });
});
