/** A shade at the foot of a scrolling box while more waits below it: phones
 * hide the scrollbar, and riders took a box cut short for the whole of it.
 * The last child of the box. Shown only where the browser drives it by scroll
 * (`scroll-cue` in app.css); elsewhere it stays hidden, as before */
export function ScrollCue() {
  return <div aria-hidden className="scroll-cue" />;
}
