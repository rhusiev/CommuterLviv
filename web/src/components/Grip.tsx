import { t } from "../lib/i18n";
import { Icon } from "./Icon";

/** The handle a reorderable row is dragged by */
export function Grip() {
  return (
    <span
      title={t.dragToOrder}
      className="cursor-grab select-none px-1 text-slate-500"
    >
      <Icon name="grip" className="size-4" />
    </span>
  );
}
