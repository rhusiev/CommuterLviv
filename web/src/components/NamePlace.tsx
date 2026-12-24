import { useEffect, useEffectEvent, useId, useRef, useState, type RefObject } from "react";
import { createPortal } from "react-dom";
import { useBackCloses } from "../lib/back";
import { t } from "../lib/i18n";
import { usePhone, useShownPart } from "../lib/screen";
import { Floating } from "./Floating";

/** "Name this place": its title, then the name's field and a filled Save on
 *  one row, as the app's sheet has them. `was` is proposed, selected, where
 *  the place has a name already. A name another place has says so, and Save
 *  becomes Replace */
export function NameForm({
  was = "",
  isTaken,
  onSave,
}: {
  was?: string;
  isTaken?: (name: string) => boolean;
  onSave: (name: string) => void;
}) {
  const id = useId();
  const [name, setName] = useState(was);
  const typed = name.trim();
  const clash = typed !== "" && (isTaken?.(typed) ?? false);
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        if (typed) onSave(typed);
      }}
      className="flex flex-col gap-1.5 p-1"
    >
      <label htmlFor={id} className="px-1 text-sm font-medium text-slate-200">
        {t.namePlace}
      </label>
      <div className="flex items-center gap-2">
        <input
          id={id}
          value={name}
          onChange={(e) => setName(e.target.value)}
          onFocus={(e) => e.currentTarget.select()}
          autoFocus
          aria-invalid={clash}
          className="field min-w-0 flex-1 py-1.5 text-base sm:text-sm"
        />
        <button
          type="submit"
          disabled={!typed}
          className="btn min-h-11 shrink-0 px-4 disabled:bg-raised/70 disabled:text-slate-400"
        >
          {clash ? t.replace : t.save}
        </button>
      </div>
      {clash && <p className="px-1 text-xs text-rose-300">{t.placeTaken}</p>}
    </form>
  );
}

/** `NameForm` floating on its own: on a phone at the foot of what the keyboard
 *  leaves in sight, where the field that opened it was; on a wider page under
 *  `anchor`. Nothing is dimmed, as it needs no protected focus: Back, Escape
 *  or a click elsewhere closes it */
export function NamePlace({
  anchor,
  was,
  isTaken,
  onSave,
  onClose,
}: {
  anchor: RefObject<HTMLElement | null>;
  was?: string;
  isTaken?: (name: string) => boolean;
  onSave: (name: string) => void;
  onClose: () => void;
}) {
  const phone = usePhone();
  const shown = useShownPart();
  const self = useRef<HTMLDivElement>(null);
  useBackCloses(true, onClose);
  const away = useEffectEvent((e: Event) => {
    if (e instanceof KeyboardEvent ? e.key === "Escape" : !self.current?.contains(e.target as Node)) onClose();
  });
  useEffect(() => {
    const on = (e: Event) => away(e);
    document.addEventListener("keydown", on);
    // On click, in the capture phase: the click that opened it is over
    document.addEventListener("click", on, true);
    return () => {
      document.removeEventListener("keydown", on);
      document.removeEventListener("click", on, true);
    };
  }, []);
  const form = <NameForm was={was} isTaken={isTaken} onSave={onSave} />;
  if (!phone)
    return (
      <Floating anchor={anchor} fill className="panel min-w-72 bg-panel p-1.5">
        <div ref={self} role="dialog" aria-label={t.namePlace}>
          {form}
        </div>
      </Floating>
    );
  return createPortal(
    <div
      className="pointer-events-none fixed inset-x-0 z-[46] flex flex-col justify-end p-3"
      style={{ top: shown?.top ?? 0, height: shown?.height ?? "100dvh" }}
    >
      <div ref={self} role="dialog" aria-label={t.namePlace} className="panel pointer-events-auto bg-panel p-1.5">
        {form}
      </div>
    </div>,
    document.body,
  );
}
