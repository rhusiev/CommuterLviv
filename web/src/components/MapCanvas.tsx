import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import type { Map as MapLibre } from "maplibre-gl";
import WORKER from "maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url";
import {
  ALL_STOPS_ZOOM,
  BOUNDS,
  savedView,
  START,
  MAX_ZOOM,
  metresPerPixel,
  MIN_ZOOM,
  pickable,
  saveView,
  screen,
  STOPS_ZOOM,
  type View,
} from "../lib/geo";
import { Hold, listenForHold } from "../lib/hold";
import { sync } from "../lib/layers";
import { ensureMapPack, loadPack } from "../lib/mapPack";
import { searchMode } from "../lib/mode";
import { registerPackProtocols, styleFromPack } from "../lib/privateMap";
import { sample, type Live } from "../lib/live";
import { knownHere, watchHere } from "../lib/position";
import type { Pace } from "../lib/traffic";
import { build, colour, R, type Sprites } from "../lib/sprites";
import { t } from "../lib/i18n";
import { fitPadding } from "../lib/padding";
import { riddenBy } from "../lib/legs";
import { journeyTags, onPlace } from "../lib/tags";
import { ink, loadStyle, styleUrl, type Theme } from "../lib/theme";
import type { Catalog, Journey, Place, Shapes } from "../lib/types";
import { LOW_FLOOR_FLAG, MOVING_FLAG, STALE_FLAG } from "../lib/wire";
import type { Held } from "./HoldMenu";
import { Icon, PATHS_WHEELCHAIR } from "./Icon";

/** The vehicle/stop overlay is a 2D canvas drawn from MapLibre's own `render`
 * event, so the two agree within a frame; drawing on a separate animation frame
 * reads the camera one frame late. No React state changes during the draw. */

/** Large enough to see and aim at over the basemap's own dots */
const STOP_R = 5;
/** How strongly a stop no route on the map calls at is drawn: at 0.35 three
 * first-time riders saw no stops at all (2026-12-23) */
const FAINT_ALPHA = 0.7;

/** A pinned stop is ringed at every zoom, a saved place is a dot with its name.
 * The ring is the quieter of the two: a pin marks a stop that is already drawn,
 * while a place is the only thing marking itself. */
const PIN_R = 6;
/** How far a planned ride's ring stands off its badge, and how thick it is */
const RIDE_RING_GAP = 4;
const RIDE_RING_W = 3;
const STALE_ALPHA = 0.45;
const PLACE_R = 5;

/** Below this a name is more clutter than help, so places are dots alone */
const LABEL_ZOOM = 12.5;
/** A journey pill's height, and the gap a pill on a saved place keeps above
 * it: more than half the name's plate, which is drawn level with the dot */
const TAG_H = 18;
const TAG_LIFT = 10;
/** Where the map comes in to on a place it is sent to, close enough to read the
 * streets around it */
const NEAR_ZOOM = 14;
const FLY_SPEED = 1.6;

const HIT = 14;
const TAU = Math.PI * 2;
/** Phone width: the `sm` breakpoint app.css hides the zoom buttons under */
const NARROW = "(width < 40rem)";

type Locating = "off" | "waiting" | "on" | "denied";
type Fix = { lat: number; lon: number; accuracy: number };

/** The glyph's disc on a marker's rim, and how its 24-unit icon is scaled in */
const CHAIR_R = 7;
const CHAIR_SCALE = 0.42;
const CHAIR = new Path2D(PATHS_WHEELCHAIR);

/** A low-floor vehicle's mark: the wheelchair glyph on a disc at `x`, `y` */
function wheelchair(g: CanvasRenderingContext2D, x: number, y: number, c: { here: string; edge: string }) {
  g.beginPath();
  g.arc(x, y, CHAIR_R, 0, TAU);
  g.fillStyle = c.here;
  g.fill();
  g.save();
  g.translate(x, y);
  g.scale(CHAIR_SCALE, CHAIR_SCALE);
  g.translate(-12, -12);
  g.strokeStyle = c.edge;
  g.lineWidth = 2.5;
  g.lineCap = "round";
  g.lineJoin = "round";
  g.stroke(CHAIR);
  g.restore();
}

function ring(g: CanvasRenderingContext2D, x: number, y: number, r: number, width: number, colour: string) {
  g.beginPath();
  g.arc(x, y, r, 0, TAU);
  g.lineWidth = width;
  g.strokeStyle = colour;
  g.stroke();
}

type Props = {
  catalog: Catalog;
  live: Live;
  /** Mark the vehicles the feed calls low floor */
  lowFloor?: boolean;
  stops: number[];
  /** Every other stop: drawn faint and clickable from `ALL_STOPS_ZOOM` */
  faint: number[];
  /** `stops` drawn at every zoom: an open line's, framed whole */
  stopsAlways?: boolean;
  selected: number | null;
  onPickStop: (i: number | null) => void;
  vehicle: number | null;
  onPickVehicle: (id: number | null) => void;
  /** A vehicle the camera keeps in the middle, until a pan lets go of it */
  tracked?: number | null;
  onUntrack?: () => void;
  /** Compared by identity, so a new object flies even to the same place */
  focus: { lat: number; lon: number } | null;
  /** `[west, south, east, north]` */
  fit: [number, number, number, number] | null;
  /** The panel lying over the map, if one is open: a fit frames clear of it */
  panel: RefObject<HTMLElement | null>;
  /** A click sets a journey end instead of choosing a stop */
  picking: boolean;
  onPickPoint: (lat: number, lon: number) => void;
  /** A long press or right click: the point, and where on the page it was */
  onHoldPoint: (at: Held) => void;
  /** Where I am was tapped and the browser refuses the location: said
   *  where a touch user reads it, not only in the button's name */
  onRefused?: () => void;
  marks: { lat: number; lon: number; label: string }[];
  /** The planner option picked: walks dotted, rides solid, each leg timed */
  journey: Journey | null;
  /** Whether `journey` starts with a walk under way */
  walking: boolean;
  /** Turns on the dot where the device is, as the locate button does, and
   * keeps the camera on it until the map is panned */
  locate: boolean;
  /** What the account kept, always on the map: stop positions and saved places */
  pinned: number[];
  places: Place[];
  shapes: Shapes | null;
  lines: number[];
  /** The route whose direction of travel is marked with chevrons */
  directed: number | null;
  traffic: Pace | null;
  theme: Theme;
  /** A panel lies over the map's side, which on a phone hides the map's
   * buttons under it */
  covered: boolean;
  /** The layers button, first of the map's buttons */
  layers: ReactNode;
  /** Its panel is open: the stack then stands over the cards, which
   *  otherwise go over it */
  layersOpen: boolean;
};

const viewOf = (m: MapLibre): View => {
  const c = m.getCenter();
  return { lat: c.lat, lon: c.lng, zoom: m.getZoom() };
};

export function MapCanvas(props: Props) {
  const {
    catalog,
    live,
    focus,
    fit,
    panel,
    locate,
    shapes,
    directed,
    traffic,
    theme,
    covered,
    layers,
    layersOpen,
  } = props;
  const box = useRef<HTMLDivElement>(null);
  const under = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const sprites = useRef<Sprites | null>(null);
  /** The props as of the last render, for the map's and the frame loop's
   * handlers, which are set up once */
  const latest = useRef(props);
  const paint = useRef(ink(theme.dark));
  const style = useRef(styleUrl(theme));
  const held = useRef<MapLibre | null>(null);
  const here = useRef<Fix | null>(null);
  /** Whether each fix centres the camera: from `locate` until a pan, and again
   * from the locate button */
  const keep = useRef(false);
  /** What the basemap's own layers draw, read again on every `styledata` */
  const beneath = useRef({ shapes, directed, traffic, dark: theme.dark });
  const [locating, setLocating] = useState<Locating>(locate ? "waiting" : "off");
  const [ready, setReady] = useState(false);
  /** The downloaded basemap's build and size, once one is held: null shows
   * the download action instead of the map */
  const [packBuilt, setPackBuilt] = useState<number | null>(null);
  const [packBusy, setPackBusy] = useState(false);
  const [packPct, setPackPct] = useState<number | null>(null);
  const [packFailed, setPackFailed] = useState(false);
  /** The basemap style itself could not be loaded: a blank map with no word
   *  for it reads as a broken app, so say so and offer another try */
  const [styleFailed, setStyleFailed] = useState(false);
  // Turning `locate` on starts the dot as the button would; off, it stays
  const [wasLocate, setWasLocate] = useState(locate);
  if (locate !== wasLocate) {
    setWasLocate(locate);
    if (locate) setLocating((was) => (was === "off" ? "waiting" : was));
  }

  // Private mode draws the basemap from the downloaded pack: no style, tile,
  // sprite or glyph request leaves the device. Without a pack the map stays
  // blank with the download action below.
  const priv = searchMode() === "private";

  // First of the effects, so every other one reads this render's
  useLayoutEffect(() => {
    latest.current = props;
    paint.current = ink(theme.dark);
    beneath.current = { shapes, directed, traffic, dark: theme.dark };
    held.current?.triggerRepaint();
  });

  // The downloaded basemap, read without asking the network: only private
  // mode keeps one, so only it looks
  useEffect(() => {
    if (!priv) return;
    let kept = true;
    void loadPack().then((pack) => {
      if (kept && pack) setPackBuilt(pack.built);
    });
    return () => {
      kept = false;
    };
  }, [priv]);

  /** One download of the whole basemap, with its progress in the button */
  const download = () => {
    setPackBusy(true);
    setPackFailed(false);
    setPackPct(null);
    void ensureMapPack((loaded, total) =>
      setPackPct(total ? Math.min(99, Math.round((loaded / total) * 100)) : null),
    ).then((pack) => {
      setPackBusy(false);
      if (pack) setPackBuilt(pack.built);
      else setPackFailed(true);
    });
  };

  useEffect(() => {
    if (priv && packBuilt === null) return;
    const el = canvas.current!;
    const g = el.getContext("2d")!;
    let map: MapLibre | null = null;
    let gone = false;
    let stopMoves = () => {};
    const hold = new Hold(({ clientX: x, clientY: y }) => {
      if (!map) return;
      const rect = map.getCanvasContainer().getBoundingClientRect();
      const at = map.unproject([x - rect.left, y - rect.top]);
      latest.current.onHoldPoint({ lat: at.lat, lon: at.lng, x, y });
    });
    let w = 0;
    let h = 0;

    const resize = () => {
      // The observer can fire once more after React has cleared the ref
      const rect = box.current?.getBoundingClientRect();
      if (!rect) return;
      const dpr = devicePixelRatio;
      w = rect.width;
      h = rect.height;
      el.width = Math.round(w * dpr);
      el.height = Math.round(h * dpr);
      el.style.width = `${w}px`;
      el.style.height = `${h}px`;
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      if (!sprites.current || sprites.current.dpr !== dpr) {
        sprites.current = build(catalog.routes, dpr);
      }
      // A map built against a box of no height keeps MapLibre's 400x300 default
      map?.resize();
    };
    const observer = new ResizeObserver(resize);
    observer.observe(box.current!);
    resize();

    const draw = () => {
      const m = map!;
      const p = screen(viewOf(m), w, h);
      const now = performance.now();
      const { lines, stops, faint, stopsAlways, selected, pinned, places, journey, walking, marks, vehicle, lowFloor } =
        latest.current;
      const c = paint.current;

      g.clearRect(0, 0, w, h);

      // Route lines first: everything else is drawn over them
      const geo = latest.current.shapes;
      if (geo) {
        g.lineJoin = "round";
        g.lineCap = "round";
        for (const i of lines) {
          const shape = geo.routes[i];
          const route = catalog.routes[i];
          if (!shape || !route) continue;
          const path = new Path2D();
          for (const line of shape.lines) {
            let first = true;
            for (const [lat, lon] of line.pts) {
              const x = p.x(lon);
              const y = p.y(lat);
              if (first) path.moveTo(x, y);
              else path.lineTo(x, y);
              first = false;
            }
          }
          // A casing under the colour keeps crossing lines readable
          g.strokeStyle = c.edge;
          g.lineWidth = 6;
          g.globalAlpha = 0.5;
          g.stroke(path);
          g.strokeStyle = colour(route.short, route.type);
          g.lineWidth = 3.5;
          g.globalAlpha = lines.length > 1 ? 0.75 : 1;
          g.stroke(path);
          g.globalAlpha = 1;
        }
      }

      // One path for many stops: one fill and one stroke, not two per circle
      const rings = (which: number[], alpha: number) => {
        const ring = new Path2D();
        for (const i of which) {
          const s = catalog.stops[i]!;
          const x = p.x(s.lon);
          const y = p.y(s.lat);
          if (x < -8 || y < -8 || x > w + 8 || y > h + 8) continue;
          ring.moveTo(x + STOP_R, y);
          ring.arc(x, y, STOP_R, 0, TAU);
        }
        g.globalAlpha = alpha;
        g.fillStyle = c.stop;
        g.strokeStyle = c.edge;
        g.lineWidth = 2;
        g.fill(ring);
        g.stroke(ring);
        g.globalAlpha = 1;
      };
      if (m.getZoom() >= ALL_STOPS_ZOOM) rings(faint, FAINT_ALPHA);
      if (stopsAlways || m.getZoom() >= STOPS_ZOOM) {
        rings(stops, 1);
        if (selected !== null && catalog.stops[selected]) {
          const s = catalog.stops[selected]!;
          g.beginPath();
          g.arc(p.x(s.lon), p.y(s.lat), STOP_R + 4, 0, TAU);
          g.lineWidth = 2;
          g.strokeStyle = c.nub;
          g.stroke();
        }
      }

      const fix = here.current;
      if (fix) {
        const x = p.x(fix.lon);
        const y = p.y(fix.lat);
        const ring = fix.accuracy / metresPerPixel(fix.lat, m.getZoom());
        if (ring > STOP_R * 2) {
          g.beginPath();
          g.arc(x, y, ring, 0, TAU);
          g.globalAlpha = 0.12;
          g.fillStyle = c.here;
          g.fill();
          g.globalAlpha = 1;
        }
        // Halo at every zoom: the 6 px dot alone is the same mark as a stop
        g.beginPath();
        g.arc(x, y, 15, 0, TAU);
        g.globalAlpha = 0.22;
        g.fillStyle = c.here;
        g.fill();
        g.globalAlpha = 0.5;
        g.lineWidth = 1.5;
        g.strokeStyle = c.here;
        g.stroke();
        g.globalAlpha = 1;
        g.beginPath();
        g.arc(x, y, 6, 0, TAU);
        g.fillStyle = c.here;
        g.fill();
        g.lineWidth = 3;
        g.strokeStyle = c.edge;
        g.stroke();
      }

      // What the account kept, over the stops and under the journey's ends
      const ringed = new Path2D();
      for (const i of pinned) {
        const s = catalog.stops[i];
        if (!s) continue;
        const x = p.x(s.lon);
        const y = p.y(s.lat);
        if (x < -PIN_R || y < -PIN_R || x > w + PIN_R || y > h + PIN_R) continue;
        ringed.moveTo(x + PIN_R, y);
        ringed.arc(x, y, PIN_R, 0, TAU);
      }
      g.globalAlpha = 0.8;
      g.lineWidth = 2;
      g.strokeStyle = c.saved;
      g.stroke(ringed);
      g.globalAlpha = 1;

      const named = m.getZoom() >= LABEL_ZOOM;
      g.font = "600 11px system-ui, sans-serif";
      g.textBaseline = "middle";
      for (const place of places) {
        const x = p.x(place.lon);
        const y = p.y(place.lat);
        if (x < -PLACE_R || y < -PLACE_R || x > w + PLACE_R || y > h + PLACE_R) continue;
        g.beginPath();
        g.arc(x, y, PLACE_R, 0, TAU);
        g.fillStyle = c.saved;
        g.fill();
        g.lineWidth = 2;
        g.strokeStyle = c.edge;
        g.stroke();
        if (!named) continue;
        // The plate keeps the name readable over a street or a route line
        const width = g.measureText(place.name).width;
        g.globalAlpha = 0.72;
        g.fillStyle = c.edge;
        g.fillRect(x + PLACE_R + 4, y - 8, width + 8, 16);
        g.globalAlpha = 1;
        g.fillStyle = c.saved;
        g.textAlign = "left";
        g.fillText(place.name, x + PLACE_R + 8, y);
      }

      const legs = journey?.legs.filter((l) => (l.pts?.length ?? 0) > 1) ?? [];
      g.lineJoin = "round";
      g.lineCap = "round";
      for (const leg of legs) {
        const path = new Path2D();
        leg.pts!.forEach(([lat, lon], k) =>
          k === 0 ? path.moveTo(p.x(lon), p.y(lat)) : path.lineTo(p.x(lon), p.y(lat)),
        );
        const route = leg.route === undefined ? undefined : catalog.routes[leg.route];
        if (leg.kind === "walk" || !route) {
          g.setLineDash([1, 7]);
          g.strokeStyle = c.stop;
          g.lineWidth = 4;
          g.stroke(path);
          g.setLineDash([]);
        } else {
          g.strokeStyle = c.edge;
          g.lineWidth = 8;
          g.stroke(path);
          g.strokeStyle = colour(route.short, route.type);
          g.lineWidth = 5;
          g.stroke(path);
        }
      }
      if (journey === null) for (const mark of marks) {
        const x = p.x(mark.lon);
        const y = p.y(mark.lat);
        g.beginPath();
        g.arc(x, y, 9, 0, TAU);
        g.fillStyle = c.nub;
        g.fill();
        g.lineWidth = 2;
        g.strokeStyle = c.edge;
        g.stroke();
        g.fillStyle = c.edge;
        g.font = "bold 11px system-ui, sans-serif";
        g.textAlign = "center";
        g.textBaseline = "middle";
        g.fillText(mark.label, x, y);
      }

      const badges = sprites.current!.badges;
      const ridden = riddenBy(journey);
      for (const [id, veh] of live.vehicles) {
        const [lat, lon, heading] = sample(veh, now);
        const x = p.x(lon);
        const y = p.y(lat);
        if (x < -R || y < -R || x > w + R || y > h + R) continue;

        // Direction wedge on the rim: solid when under way, outlined when standing
        g.globalAlpha = veh.flags & STALE_FLAG ? STALE_ALPHA : 1;
        const a = ((heading - 90) * Math.PI) / 180;
        const cos = Math.cos(a);
        const sin = Math.sin(a);
        g.beginPath();
        g.moveTo(x + cos * (R + 5), y + sin * (R + 5));
        g.lineTo(x + cos * R - sin * 5, y + sin * R + cos * 5);
        g.lineTo(x + cos * R + sin * 5, y + sin * R - cos * 5);
        g.closePath();
        if (veh.flags & MOVING_FLAG) {
          g.fillStyle = c.nub;
          g.fill();
        } else {
          g.lineWidth = 1.5;
          g.lineJoin = "round";
          g.strokeStyle = c.nub;
          g.stroke();
        }

        const badge = badges[veh.route];
        if (!badge) {
          g.globalAlpha = 1;
          continue;
        }
        g.drawImage(badge, x - R, y - R, R * 2, R * 2);
        if (ridden.has(id)) ring(g, x, y, R + RIDE_RING_GAP, RIDE_RING_W, c.here);
        if (lowFloor && veh.flags & LOW_FLOOR_FLAG) wheelchair(g, x + R, y + R, c);
        if (id === vehicle) ring(g, x, y, R + 3, 2, c.nub);
        g.globalAlpha = 1;
      }

      // Timestamps only, one pill per stop; durations stay in the planner's
      // list. The pills name the ends while the journey is drawn, so the A/B
      // marks rest until it is cleared. On a saved place a pill stands above
      // it, clear of the name.
      const tags: PlacedTag[] = journeyTags(legs, walking).map((tag) => ({
        x: p.x(tag.lon),
        y: p.y(tag.lat),
        rise: onPlace(tag, places) ? -(TAG_H / 2 + TAG_LIFT) : 0,
        text: tag.text,
      }));
      placeTags(g, c, tags);

      // Vehicles move between camera changes while they ease to a report; then
      // nothing moves until the next one, a fix or a prop change asks again
      if (now < live.easingUntil) m.triggerRepaint();
    };

    void Promise.all([import("maplibre-gl"), import("maplibre-gl/dist/maplibre-gl.css")]).then(async ([{ Map, AttributionControl, setWorkerUrl, addProtocol }]) => {
      if (gone) return;
      // Left alone maplibre looks for `maplibre-gl-worker.mjs` beside its own
      // module, which neither the dev optimiser nor the build serves: no tile
      // is then fetched and nothing is logged
      setWorkerUrl(WORKER);
      // From the pack in private mode: every tile, sprite and glyph answers
      // from the device through the two protocols, so nothing is fetched
      if (priv) registerPackProtocols({ addProtocol });
      const style = priv ? styleFromPack(latest.current.theme.id) : await loadStyle(latest.current.theme);
      if (gone) return;
      if (!style) {
        setStyleFailed(true);
        return;
      }
      // The view last left; on a first visit `START`, moved below to where
      // the device already is when the browser can say
      const saved = savedView();
      const v = saved ?? START;
      map = new Map({
        container: under.current!,
        style,
        center: [v.lon, v.lat],
        zoom: v.zoom,
        minZoom: MIN_ZOOM,
        maxZoom: MAX_ZOOM,
        maxBounds: BOUNDS,
        renderWorldCopies: false,
        dragRotate: false,
        pitchWithRotate: false,
        touchPitch: false,
        attributionControl: false,
        locale: t.mapLocale,
        canvasContextAttributes: { antialias: false, powerPreference: "high-performance" },
      });
      map.touchZoomRotate.disableRotation();
      map.keyboard.disableRotation();
      // No compass: the overlay projects from centre and zoom alone, so
      // rotation is disabled and the map is held at north. The zoom buttons
      // are the map stack's own, below
      // On a phone the foot holds the search and the tab bar, and the (i) in
      // the bottom corner sat over both: it stands in the free top-left there
      const narrow = matchMedia(NARROW).matches;
      map.addControl(new AttributionControl({ compact: true }), narrow ? "top-left" : "bottom-right");
      // A compact attribution opens on its own and stays open until the first
      // drag; on a phone it then runs over the map. The (i) still opens it
      if (narrow) {
        map.once("idle", () =>
          map?.getContainer().querySelector(".maplibregl-compact-show")?.classList.remove("maplibregl-compact-show"),
        );
      }

      // A style that cannot load at all (its URL handed to MapLibre when the
      // fetch failed) errors before the first load: say so on screen instead
      // of leaving a blank map. Errors after a loaded style - a tile here or
      // there - stay console-only, as before
      let styleReady = false;
      map.on("load", () => {
        styleReady = true;
        setStyleFailed(false);
      });
      map.on("error", (e) => {
        console.warn("basemap:", e.error?.message ?? e);
        if (!styleReady) setStyleFailed(true);
      });
      map.on("moveend", () => saveView(viewOf(map!)));
      // A first visit opens around where the device already is, once the
      // browser says, unless the camera has moved since, by a hand, a card or
      // a fit. A view left before is the rider's own and stays
      if (!saved) {
        void knownHere().then((at) => {
          if (!at || gone || !map) return;
          // A resize fires `movestart` too, so a move is told by the camera
          // having left where it opened
          const c = map.getCenter();
          if (c.lat !== START.lat || c.lng !== START.lon || map.getZoom() !== START.zoom) return;
          map.jumpTo({ center: [at.lon, at.lat], zoom: START.zoom });
        });
      }
      // A pan lets go of the dot; a zoom keeps it in the middle
      map.on("dragstart", () => {
        keep.current = false;
        if (latest.current.tracked != null) latest.current.onUntrack?.();
      });
      // Android's browsers raise a long press as `contextmenu` too, iOS Safari
      // does not, so a long press is also told from the touches
      listenForHold(map.getCanvasContainer(), hold);
      map.on("movestart", () => hold.cancel());
      map.on("contextmenu", (e) => {
        if (hold.menu()) return;
        const { clientX: x, clientY: y } = e.originalEvent;
        latest.current.onHoldPoint({ lat: e.lngLat.lat, lon: e.lngLat.lng, x, y });
      });
      map.on("click", (e) => {
        if (latest.current.picking) {
          latest.current.onPickPoint(e.lngLat.lat, e.lngLat.lng);
          return;
        }
        const p = screen(viewOf(map!), w, h);
        // Vehicles first: they are drawn over the stops
        let veh: number | null = null;
        let vehD = R * R;
        for (const [id, v] of live.vehicles) {
          const [lat, lon] = sample(v);
          const dx = p.x(lon) - e.point.x;
          const dy = p.y(lat) - e.point.y;
          const d = dx * dx + dy * dy;
          if (d < vehD) {
            vehD = d;
            veh = id;
          }
        }
        if (veh !== null) {
          latest.current.onPickVehicle(veh);
          latest.current.onPickStop(null);
          return;
        }

        let best: number | null = null;
        let bestD = HIT * HIT;
        const { stops, faint } = latest.current;
        for (const i of pickable(map!.getZoom(), stops, faint)) {
          const s = catalog.stops[i]!;
          const dx = p.x(s.lon) - e.point.x;
          const dy = p.y(s.lat) - e.point.y;
          const d = dx * dx + dy * dy;
          if (d < bestD) {
            bestD = d;
            best = i;
          }
        }
        latest.current.onPickVehicle(null);
        latest.current.onPickStop(best);
      });
      map.on("render", draw);
      stopMoves = live.onMove(() => map?.triggerRepaint());
      // Every style swap throws the sources and layers away and leaves this the
      // only notice of it, so the layers are rebuilt from here rather than from
      // the effect that asked for the new style
      map.on("styledata", () => sync(map!, beneath.current));
      held.current = map;
      setReady(true);
      resize();
      if (import.meta.env.DEV) (window as { lvivMap?: MapLibre }).lvivMap = map;
    });

    return () => {
      gone = true;
      stopMoves();
      hold.cancel();
      observer.disconnect();
      held.current = null;
      setReady(false);
      map?.remove();
    };
  }, [catalog, live, packBuilt, priv]);

  useEffect(() => {
    if (ready && held.current) sync(held.current, { shapes, directed, traffic, dark: theme.dark });
  }, [ready, shapes, directed, traffic, theme]);

  // `setStyle` keeps the camera, the gestures and the overlay. The style is
  // fetched rather than given as a URL, so it is revalidated and not held in
  // the browser's cache for a week. In private mode every theme's style is in
  // the pack instead, so switching is a local `setStyle` and no request.
  useEffect(() => {
    if (priv) {
      if (packBuilt === null) return;
      const key = `pack:${theme.id}`;
      if (key === style.current) return;
      style.current = key;
      const spec = styleFromPack(theme.id);
      if (spec && style.current === key) held.current?.setStyle(spec);
      return;
    }
    const url = styleUrl(theme);
    if (url === style.current) return;
    style.current = url;
    void loadStyle(theme).then((spec) => {
      if (style.current === url) held.current?.setStyle(spec);
    });
  }, [theme, priv, packBuilt]);

  // The map is created a dynamic import late, so the first fit or focus can
  // arrive before it exists: poll rather than drop it
  useEffect(() => {
    if (!fit) return;
    let timer = 0;
    const go = () => {
      const m = held.current;
      if (!m) {
        timer = window.setTimeout(go, 100);
        return;
      }
      const padding = fitPadding(
        m.getContainer().getBoundingClientRect(),
        panel.current?.getBoundingClientRect() ?? null,
      );
      m.fitBounds([fit[0], fit[1], fit[2], fit[3]], { padding, duration: 800 });
    };
    go();
    return () => clearTimeout(timer);
  }, [fit, panel]);

  useEffect(() => {
    if (!focus) return;
    let timer = 0;
    const go = () => {
      const m = held.current;
      if (!m) {
        timer = window.setTimeout(go, 100);
        return;
      }
      m.flyTo({ center: [focus.lon, focus.lat], zoom: Math.max(m.getZoom(), NEAR_ZOOM), speed: FLY_SPEED });
    };
    go();
    return () => clearTimeout(timer);
  }, [focus]);

  useEffect(() => {
    keep.current = locate;
  }, [locate]);

  // A boolean and not the state: the watch must not restart when the first fix
  // turns "waiting" into "on"
  const tracking = locating === "waiting" || locating === "on";
  /** The rider tapped Where I am for the fix being waited for */
  const asked = useRef(false);
  useEffect(() => {
    if (!tracking) return;
    // Only the first fix moves the camera
    let first = true;
    return watchHere(
      (pos) => {
        const { latitude, longitude, accuracy } = pos.coords;
        here.current = { lat: latitude, lon: longitude, accuracy };
        held.current?.triggerRepaint();
        if (first) {
          first = false;
          held.current?.flyTo({ center: [longitude, latitude], zoom: NEAR_ZOOM, speed: FLY_SPEED });
        } else if (keep.current) {
          held.current?.easeTo({ center: [longitude, latitude] });
        }
        setLocating("on");
        asked.current = false;
      },
      (err) => {
        // A fix that could not be had this time is followed by the next one;
        // only a refusal ends the watch
        if (err.code !== err.PERMISSION_DENIED) return;
        here.current = null;
        held.current?.triggerRepaint();
        setLocating("denied");
        if (asked.current) latest.current.onRefused?.();
        asked.current = false;
      },
    );
  }, [tracking]);

  // Every frame while a vehicle is followed: it moves between reports, eased
  const tracked = props.tracked ?? null;
  useEffect(() => {
    if (tracked === null || !ready) return;
    let frame = 0;
    const keepOn = () => {
      const m = held.current;
      const v = live.vehicles.get(tracked);
      if (m && v) {
        const [lat, lon] = sample(v, performance.now());
        const at = m.getCenter();
        if (at.lat !== lat || at.lng !== lon) m.jumpTo({ center: [lon, lat] });
      }
      frame = requestAnimationFrame(keepOn);
    };
    keepOn();
    return () => cancelAnimationFrame(frame);
  }, [tracked, ready, live]);

  // No pack, no map: the stops and the journey need the basemap's
  // projection, so a blank stays a blank with the download action
  if (priv && packBuilt === null)
    return (
      <div ref={box} className="absolute inset-0">
        <div className="flex h-full flex-col items-center justify-center gap-2">
          <p className="rounded-full bg-panel px-3 py-1 text-xs text-slate-400">{t.noBasemap}</p>
          <button onClick={download} disabled={packBusy} className="btn-quiet">
            {packBusy && packPct !== null ? t.downloadingMap(packPct) : t.downloadMap}
          </button>
          {packFailed && <p className="px-4 text-center text-xs text-rose-300">{t.noCity}</p>}
        </div>
      </div>
    );

  return (
    <div ref={box} className="absolute inset-0 touch-none">
      {/* MapLibre's stylesheet makes its container `position: relative`, and it
          loads after Tailwind, so `inset-0` alone would leave it 0 px tall */}
      <div ref={under} className="absolute h-full w-full" />
      <canvas ref={canvas} className="pointer-events-none absolute inset-0" />
      {styleFailed && !priv && (
        <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center gap-2 px-3">
          <p className="panel max-w-sm px-3 py-1.5 text-center text-sm text-slate-300">{t.mapFailed}</p>
          <button onClick={() => location.reload()} className="btn-quiet pointer-events-auto">
            {t.tryAgain}
          </button>
        </div>
      )}
      {/* The map's buttons, one stack in one order on every size and in the
          app: layers, where I am, zoom. On a phone it stands at the middle
          right, within a thumb's reach (layout rules); above, under the
          header. A card open over it goes on top, unless the layers are open */}
      <div
        className={`absolute right-3 top-1/2 ${layersOpen ? "z-30" : "z-10"} flex -translate-y-1/2 flex-col items-center gap-2 sm:top-19 sm:translate-y-0 ${
          covered ? "max-sm:hidden" : ""
        }`}
      >
        <div className="relative">{layers}</div>
        <button
          onClick={() => {
            if (locating === "on" && here.current) {
              const f = here.current;
              held.current?.flyTo({ center: [f.lon, f.lat], zoom: NEAR_ZOOM, speed: FLY_SPEED });
              keep.current = locate;
            } else if (locating === "denied") {
              props.onRefused?.();
            } else {
              asked.current = true;
              setLocating("waiting");
            }
          }}
          title={locating === "denied" ? t.noFix.refused : t.whereAmI}
          aria-label={locating === "denied" ? t.noFix.refused : t.whereAmI}
          className={`fab ${
            locating === "denied"
              ? "text-slate-600"
              : locating === "on"
                ? "text-accent"
                : "text-slate-300 hover:text-slate-100"
          }`}
        >
          <Icon name="follow" />
        </button>
        <button
          onClick={() => held.current?.zoomIn()}
          title={t.zoomIn}
          aria-label={t.zoomIn}
          className="fab text-slate-300 hover:text-slate-100"
        >
          <Icon name="plus" />
        </button>
        <button
          onClick={() => held.current?.zoomOut()}
          title={t.zoomOut}
          aria-label={t.zoomOut}
          className="fab text-slate-300 hover:text-slate-100"
        >
          <Icon name="minus" />
        </button>
      </div>
    </div>
  );
}

/** A journey tag on the screen: its stop at `x, y`, its pill's centre `rise`
 * px below that, so negative is above */
type PlacedTag = { x: number; y: number; rise: number; text: string };

/** Journey tags, each stepped aside until it clears the ones already drawn.
 * A pill that had to move keeps a leader line to its stop, so stepping aside
 * on zoom-out never reads as teleporting somewhere else. */
function placeTags(
  g: CanvasRenderingContext2D,
  c: ReturnType<typeof ink>,
  tags: PlacedTag[],
) {
  const drawn: { x0: number; y0: number; x1: number; y1: number }[] = [];
  for (const tag of tags) {
    g.font = "bold 11px system-ui, sans-serif";
    const w = g.measureText(tag.text).width + 10;
    for (const step of [0, -22, 22, -44, 44]) {
      const dy = tag.rise + step;
      const x0 = tag.x - w / 2;
      const y0 = tag.y - TAG_H / 2 + dy;
      const clear = drawn.every(
        (r) => x0 + w < r.x0 - 2 || x0 > r.x1 + 2 || y0 + TAG_H < r.y0 - 2 || y0 > r.y1 + 2,
      );
      if (!clear) continue;
      drawn.push({ x0, y0, x1: x0 + w, y1: y0 + TAG_H });
      if (step !== 0) {
        g.globalAlpha = 0.7;
        g.strokeStyle = c.edge;
        g.lineWidth = 1;
        g.beginPath();
        g.moveTo(tag.x, tag.y + dy - Math.sign(dy) * (TAG_H / 2));
        g.lineTo(tag.x, tag.y);
        g.stroke();
        g.globalAlpha = 1;
      }
      plate(g, c, tag.x, tag.y + dy, w, tag.text);
      break;
    }
  }
}

/** A small plate with a time on it, centred where put */
function plate(
  g: CanvasRenderingContext2D,
  c: ReturnType<typeof ink>,
  x: number,
  y: number,
  w: number,
  text: string,
) {
  g.beginPath();
  g.roundRect(x - w / 2, y - 9, w, 18, 9);
  g.fillStyle = c.nub;
  g.fill();
  g.lineWidth = 1;
  g.strokeStyle = c.edge;
  g.stroke();
  g.fillStyle = c.edge;
  g.textAlign = "center";
  g.textBaseline = "middle";
  g.fillText(text, x, y);
}
