import type { ButtonHTMLAttributes, Ref } from "react";

/** A choice, outlined; the one chosen is filled as well. `className` sets its
 *  sides' padding and width, which differ between a row of equal choices and
 *  a wrapping set */
export function ChoiceButton({
  on,
  className = "",
  ref,
  ...rest
}: { on: boolean; ref?: Ref<HTMLButtonElement> } & ButtonHTMLAttributes<HTMLButtonElement>) {
  return (
    <button
      ref={ref}
      {...rest}
      className={`flex h-11 items-center gap-1.5 rounded-full ring-1 outline-none focus-visible:ring-2 focus-visible:ring-accent ${
        on ? "bg-accent/15 text-accent ring-accent/60" : "text-slate-300 ring-white/15 hover:bg-white/5"
      } ${className}`}
    />
  );
}
