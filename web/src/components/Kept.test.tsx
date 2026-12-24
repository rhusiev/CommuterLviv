import { useState } from "react";
import { act, create } from "react-test-renderer";
import { describe, expect, test } from "vitest";
import { Kept } from "./Kept";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

/** Stands for the journey panel: what it found and the pace chosen are state */
function Found() {
  const [found, setFound] = useState("none");
  return <button onClick={() => setFound("3 options")}>{found}</button>;
}

const text = (r: ReturnType<typeof create>) => r.root.findByType("button").children.join("");

describe("Kept", () => {
  test("holds what a panel found while another tab is up", async () => {
    let r!: ReturnType<typeof create>;
    await act(() => {
      r = create(
        <Kept open>
          <Found />
        </Kept>,
      );
    });
    await act(() => r.root.findByType("button").props.onClick());
    expect(text(r)).toBe("3 options");

    await act(() =>
      r.update(
        <Kept open={false}>
          <Found />
        </Kept>,
      ),
    );
    expect(r.root.findByType("div").props.className).toBe("hidden");

    await act(() =>
      r.update(
        <Kept open>
          <Found />
        </Kept>,
      ),
    );
    expect(r.root.findByType("div").props.className).toBe("contents");
    expect(text(r)).toBe("3 options");
  });
});
