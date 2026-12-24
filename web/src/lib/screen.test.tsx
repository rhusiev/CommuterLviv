/** Whether the page makes room for a keyboard, mounted through `act` over a
 * stand-in document: there is no DOM here */

import { beforeEach, describe, expect, test, vi } from "vitest";
import { act, create } from "react-test-renderer";
import { FLOATING, useTyping } from "./screen";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("window", globalThis);

/** A text field, in a floating layer or not */
const field = (floating: boolean) => ({
  matches: () => true,
  closest: (sel: string) => (floating && sel === `[${FLOATING}]` ? {} : null),
});

const doc = Object.assign(new EventTarget(), { activeElement: null as unknown });

beforeEach(() => {
  vi.stubGlobal("document", doc);
  doc.activeElement = null;
});

function typingAfterFocus(floating: boolean) {
  let typing: boolean | null = null;
  function Probe() {
    typing = useTyping();
    return null;
  }
  let r: ReturnType<typeof create> | null = null;
  act(() => {
    r = create(<Probe />);
  });
  act(() => {
    doc.activeElement = field(floating);
    doc.dispatchEvent(new Event("focusin"));
  });
  act(() => r!.unmount());
  return typing;
}

describe("useTyping", () => {
  test("makes room for a field on the page", () => {
    expect(typingAfterFocus(false)).toBe(true);
  });

  test("moves nothing for a field in a floating layer, as the save-set popover's", () => {
    expect(typingAfterFocus(true)).toBe(false);
  });
});
