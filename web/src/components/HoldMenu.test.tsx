import { renderToStaticMarkup } from "react-dom/server";
import { expect, test, vi } from "vitest";
import { t } from "../lib/i18n";
import { HoldMenu } from "./HoldMenu";

// The menu keeps itself on the page by the window's size
vi.stubGlobal("window", { innerWidth: 390, innerHeight: 844 });

test("the held point offers from before to, as the stop card does", () => {
  const html = renderToStaticMarkup(
    <HoldMenu
      at={{ lat: 49.84, lon: 24.03, x: 10, y: 10 }}
      label="Point on the map"
      isTaken={() => false}
      onSave={() => {}}
      onTo={() => {}}
      onFrom={() => {}}
      onNear={() => {}}
      onClose={() => {}}
    />,
  );
  expect(html.indexOf(t.fromHere)).toBeLessThan(html.indexOf(t.toHere));
});
