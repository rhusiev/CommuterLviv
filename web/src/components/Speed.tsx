import { t } from "../lib/i18n";
import { WALK_KMH } from "../lib/walking";
import { Icon } from "./Icon";

/** A walking speed, a step at a time, within `range` */
export function Speed({
  kmh,
  onKmh,
  range = WALK_KMH,
}: {
  kmh: number;
  onKmh: (kmh: number) => void;
  range?: { min: number; max: number; step: number };
}) {
  const { min, max, step } = range;
  return (
    <span className="flex items-center gap-1">
      <button onClick={() => onKmh(kmh - step)} disabled={kmh <= min} title={t.slower} aria-label={t.slower} className="btn-quiet px-2 disabled:opacity-40">
        <Icon name="minus" className="size-4" />
      </button>
      <span className="w-24 whitespace-nowrap text-center text-sm tabular-nums">{t.kmh(kmh)}</span>
      <button onClick={() => onKmh(kmh + step)} disabled={kmh >= max} title={t.faster} aria-label={t.faster} className="btn-quiet px-2 disabled:opacity-40">
        <Icon name="plus" className="size-4" />
      </button>
    </span>
  );
}
