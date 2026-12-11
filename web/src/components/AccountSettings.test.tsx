import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test, vi } from "vitest";
import type { Lang } from "../lib/i18n";
import type { SearchMode } from "../lib/mode";

/** The settings as drawn in `lang` with `mode`, which the strings and mode
 * modules read as they load */
async function settings(lang: Lang, mode: SearchMode) {
  localStorage.setItem("commuterlviv.lang", lang);
  localStorage.setItem("commuterlviv.searchMode", JSON.stringify(mode));
  vi.resetModules();
  const { AccountSettings } = await import("./AccountSettings");
  return renderToStaticMarkup(
    <AccountSettings passwordChange={false} onOut={() => {}} guest onSignIn={() => {}} />,
  );
}

describe("AccountSettings", () => {
  test("says in private mode that a search cannot be reported", async () => {
    expect(await settings("en", "private")).toContain(
      "Reports are off in private mode. Switch to online to report a search.",
    );
    expect(await settings("uk", "private")).toContain(
      "Звіти вимкнено в приватному режимі. Перемкніться в онлайн, щоб повідомити про пошук.",
    );
  });

  test("hides the note online", async () => {
    expect(await settings("en", "online")).not.toContain("Reports are off");
    expect(await settings("uk", "online")).not.toContain("Звіти вимкнено");
  });
});
