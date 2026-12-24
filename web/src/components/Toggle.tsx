import { type ReactNode, useId } from "react";
import { Why } from "./Why";

/** An on/off setting: its label, an optional ⓘ with the setting's optional
 *  explanation, and a switch at the row's end - the phone's switch, not the
 *  browser's checkbox. The label and the switch both turn it; the ⓘ sits
 *  outside the label, so opening it changes nothing. A `value` it turns on
 *  stands before the switch, on its row */
export function Toggle(p: {
  label: string;
  on: boolean;
  onChange: (on: boolean) => void;
  disabled?: boolean;
  why?: string;
  /** Before the switch, on the same row: the value the setting turns on */
  value?: ReactNode;
}) {
  const id = useId();
  const cursor = p.disabled ? "cursor-not-allowed" : "cursor-pointer";
  return (
    <div
      className={`flex min-h-11 items-center rounded-md pl-2 text-sm text-slate-300 ${
        p.disabled ? "opacity-50" : ""
      }`}
    >
      {/* No hover on the row: it lights only what acts, the text */}
      <label htmlFor={id} className={`flex min-h-11 items-center ${cursor} ${p.disabled ? "" : "hover:text-slate-100"}`}>
        {p.label}
      </label>
      {p.why && <Why why={p.why} label={p.label} />}
      {p.value && <span className="ml-auto pl-2">{p.value}</span>}
      {/* The switch alone: only it and the text turn the setting, not the
          empty span between them */}
      <label htmlFor={id} className={`${p.value ? "" : "ml-auto"} flex min-h-11 min-w-11 items-center justify-end pr-2 ${cursor}`}>
        <input
          id={id}
          type="checkbox"
          role="switch"
          checked={p.on}
          disabled={p.disabled}
          onChange={(e) => p.onChange(e.target.checked)}
          className="relative h-5 w-9 shrink-0 cursor-[inherit] appearance-none rounded-full bg-slate-600 outline-none transition-colors before:absolute before:top-0.5 before:left-0.5 before:size-4 before:rounded-full before:bg-white before:transition-transform checked:bg-accent checked:before:translate-x-4 focus-visible:ring-2 focus-visible:ring-accent/70 motion-reduce:transition-none motion-reduce:before:transition-none"
        />
      </label>
    </div>
  );
}
