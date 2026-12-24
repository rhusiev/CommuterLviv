import { expect, test } from "vitest";
import { t } from "./i18n";

test("a distance is said to 10 m, then to 0.1 km, in either language", () => {
  // The clients measure a metre or two apart: 501 and 498 read alike
  expect(t.away(501)).toBe(t.away(498));
  expect(t.away(501)).toMatch(/^500 (m|м)$/);
  expect(t.away(996)).toMatch(/^1 (km|км)$/);
});

test("a count of backups is a number and its noun, never a label and a value", () => {
  expect(t.backupCount(2)).toMatch(/^2 (backups|запасні)$/);
  expect(t.backupCount(5)).toMatch(/^5 (backups|запасних)$/);
});

test("a count of search results takes the form its number takes", () => {
  expect(t.foundCount(1)).toMatch(/^1 (result|результат)$/);
  expect(t.foundCount(3)).toMatch(/^3 (results|результати)$/);
  expect(t.foundCount(11)).toMatch(/^11 (results|результатів)$/);
});

test("the day a later journey leaves reads mid-sentence, not capitalized", () => {
  expect(t.followLaterTitle(1, "Wed 23 Dec", "09:00")).toMatch(/ (tomorrow at|завтра о) 09:00$/);
  expect(t.followLaterTitle(0, "Wed 23 Dec", "21:00")).toMatch(/ (today at|сьогодні о) 21:00$/);
  expect(t.followLaterTitle(2, "Wed 23 Dec", "09:00")).toMatch(/ Wed 23 Dec (at|о) 09:00$/);
});

test("the search's hint names the control for the stops near, by its own words (B-8)", () => {
  expect(t.searchHint).toContain(t.nearMe);
});
