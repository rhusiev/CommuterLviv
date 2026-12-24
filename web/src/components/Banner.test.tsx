import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import { t } from "../lib/i18n";
import { Banner } from "./Banner";

test("closes with the icon set's cross on a full touch target, not a typed glyph (B-9)", () => {
  const html = renderToStaticMarkup(<Banner tone="warn" text="Location is blocked" onClose={() => {}} />);
  const close = html.match(new RegExp(`<button[^>]*aria-label="${t.close}"[^>]*>(.*?)</button>`));

  expect(close?.[1]).toMatch(/^<svg/);
  expect(close?.[1]).not.toMatch(/[✕×]/);
  expect(close?.[0]).toContain("size-11");
});
