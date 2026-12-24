import { t } from "../lib/i18n";
import { Icon } from "./Icon";

/** A cross that closes the card or panel it sits in */
export function Close({ onClick }: { onClick: () => void }) {
  return (
    <button
      onClick={onClick}
      title={t.close}
      aria-label={t.close}
      className="flex size-11 shrink-0 items-center justify-center rounded-control text-slate-400 transition-colors hover:bg-raised/70 hover:text-slate-200"
    >
      <Icon name="clear" />
    </button>
  );
}

/** A cross that removes the row it sits in. An icon alone says nothing to a
 * screen reader, so `title` is required and names what goes */
export function Remove({ onClick, title }: { onClick: () => void; title: string }) {
  return (
    <button
      title={title}
      aria-label={title}
      onClick={onClick}
      className="rounded-control px-2 py-1.5 text-xs text-slate-400 transition-colors hover:bg-raised/70 hover:text-rose-300"
    >
      <Icon name="clear" className="size-4" />
    </button>
  );
}
