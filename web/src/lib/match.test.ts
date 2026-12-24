import { readFileSync } from "node:fs";
import { describe, expect, test } from "vitest";
import { fold, score, within, words } from "./match";

/** What NFKD folds each Latin and Cyrillic letter to, which the app's
 * hand-written folding is checked against too (`tests/fold_test.py`) */
const FOLDS: [string, string][] = JSON.parse(
  readFileSync(new URL("../../../tests/fold_cases.json", import.meta.url), "utf8"),
).cases;

const of = (q: string, name: string) => score(words(q), words(name));

describe("match", () => {
  test("words match in any order, by prefix", () => {
    expect(of("шевч пл", "Площа Шевченка")).toBeGreaterThan(0);
    expect(of("ринок", "Площа Ринок")).toBeGreaterThan(0);
  });

  test("й and ї fold, apostrophes are not typed", () => {
    expect(of("иорд", "Йорданська")).toBe(of("йорд", "Йорданська"));
    expect(of("обєднання", "Обʼєднання")).toBeGreaterThan(0);
  });

  test("one slip is forgiven in a longer word, none in a short one", () => {
    expect(of("стрийска", "Стрийська")).toBeGreaterThan(0);
    expect(of("рнк", "Ринок")).toBe(0);
    expect(of("xyz", "Площа Ринок")).toBe(0);
  });

  test("a prefix outranks a slip", () => {
    expect(of("стрийсь", "Стрийська")).toBeGreaterThan(of("стрийска", "Стрийська"));
  });

  test("a whole word outranks a prefix, so a code finds its own stop first", () => {
    expect(of("61", "Площа Ринок (61)")).toBeGreaterThan(of("61", "Хімічна (616)"));
    expect(of("ринок", "Ринок Шувар")).toBeGreaterThan(of("ринок", "Ринковий"));
  });

  test("every letter folds as the app folds it", () => {
    expect(FOLDS.map(([c]) => [c, fold(c)])).toEqual(FOLDS);
  });

  test("a list looked through keeps its own order, narrowed from the first letter", () => {
    const kept = ["Робота", "Ринок", "Рясне"];
    const same = (s: string) => s;

    expect(within(kept, "", same)).toEqual(kept);
    expect(within(kept, "р", same)).toEqual(kept);
    expect(within(kept, "ри", same)).toEqual(["Ринок"]);
    expect(within(kept, "xyz", same)).toEqual([]);
  });
});
