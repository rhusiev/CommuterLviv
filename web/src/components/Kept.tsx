import type { ReactNode } from "react";

/** Keeps its children mounted while another tab is up, so what they hold -
 *  the journey found, the option open, the pace chosen - is still there when
 *  the tab is back. Closed, it takes no room and nothing of it is read out;
 *  open, it leaves no box of its own, so the child is placed as without it. */
export function Kept({ open, children }: { open: boolean; children: ReactNode }) {
  return <div className={open ? "contents" : "hidden"}>{children}</div>;
}
