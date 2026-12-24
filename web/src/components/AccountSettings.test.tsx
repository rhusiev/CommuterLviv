import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, test, vi } from "vitest";
import type { Lang } from "../lib/i18n";
import type { SearchMode } from "../lib/mode";

/** The settings as drawn in `lang` with `mode`, which the strings and mode
 * modules read as they load */
async function settings(lang: Lang, mode: SearchMode, account = false) {
  localStorage.setItem("commuterlviv.lang", lang);
  localStorage.setItem("commuterlviv.searchMode", JSON.stringify(mode));
  vi.resetModules();
  const { AccountSettings } = await import("./AccountSettings");
  return renderToStaticMarkup(
    account ? (
      <AccountSettings passwordChange onOut={() => {}} />
    ) : (
      <AccountSettings passwordChange={false} onOut={() => {}} guest onSignIn={() => {}} />
    ),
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

  test("lists the app's groups in the app's order, saying which row only the phone app has", async () => {
    const html = await settings("en", "online", true);
    // After the reset, in the language the settings were drawn in
    const { t } = await import("../lib/i18n");
    const at = [
      t.language,
      t.settingsJourneys,
      t.walkSpeed,
      t.journeyRefresh,
      t.followAway,
      t.phoneAppOnly,
      t.settingsPrivacy,
      t.privateMode,
      t.settingsServer,
      t.signOut,
    ].map((s) => html.indexOf(`>${s}<`));

    expect(at.every((i) => i >= 0)).toBe(true);
    expect(at).toEqual([...at].sort((a, b) => a - b));
    // One heading over the journeys' settings, and no sentence under a row
    expect(html).not.toContain(`>${t.paces}<`);
    expect(html).not.toContain(`>${t.journeyRefreshHint}<`);
  });

  test("marks the language chosen with the app's check, not a fill that reads as an action (A-10)", async () => {
    const html = await settings("en", "online", true);
    const english = html.match(/<button[^>]*aria-pressed="true"[^>]*>English<svg[^]*?<\/button>/)?.[0] ?? "";
    expect(english).toContain("M5 12l5 5 9-10");
    expect(english).not.toContain("bg-accent");
  });

  test("keeps the hurrying pace on the switch's row, its room held while off (A-14)", async () => {
    const html = await settings("en", "online", true);
    const { t } = await import("../lib/i18n");
    const row = html.slice(html.indexOf(t.hurrySpeed), html.indexOf(t.closeOptions));
    expect(row).toContain(`aria-label="${t.faster}"`);
    expect(row).toContain('role="switch"');
  });
});
