"""Traffic streets: consecutive cells of a shape drawn as one line, pooled
across shapes that run down the same street, with the ends of each shape --
its layover tails -- laid but contributing no units of their own."""
import numpy as np

from commuterlviv import network
from commuterlviv.live import traffic

LENGTH = 1000.0
CELLS = 10
STEP = LENGTH / CELLS
# cells dropped at each end: int(min(TERMINUS / STEP, CELLS / 2)) = 2, plus the
# cell it lands in
EDGE = 3


class _Shape:
    """A straight street along +x, vertices every 50 m."""

    def __init__(self, length=LENGTH, cells=CELLS):
        self.length = length
        self.cells = cells
        self.cum = np.arange(0.0, length + 50.0, 50.0)
        self.xy = np.column_stack([self.cum, np.zeros_like(self.cum)])

    def at(self, s):
        s = np.asarray(s, dtype=float)
        return np.column_stack([s, np.zeros_like(s)])


class _Net:
    def __init__(self, shapes):
        self.shapes = shapes
        self.trip_shape = {f"t{i}": sid for i, sid in enumerate(shapes)}
        self.trip_route = {t: "r" for t in self.trip_shape}
        self.routes = {"r": {"type": "bus"}}


class _Model:
    def __init__(self, shapes):
        self.shape_base = {}
        units = []
        for sid, shape in shapes.items():
            self.shape_base[sid] = len(units)
            units += list(range(len(units), len(units) + shape.cells))
        self.unit = np.array(units)


def _xy(line):
    return network.to_xy(*np.array(line).T)


def test_consecutive_cells_are_one_line_and_the_tails_are_laid():
    net = _Net({"a": _Shape()})
    out = traffic.segments(net, _Model(net.shapes))

    # three simplified lines the whole shape long: tail, middle, tail. The
    # line does not stop 200 m short at either end, and each tail is its own
    # line so the middle's colour cannot paint it
    assert len(out["lines"]) == 3
    spans = [(_xy(line)[0][0], _xy(line)[-1][0]) for line in out["lines"]]
    for (lo, hi), want in zip(spans, [(0.0, 300.0), (300.0, 700.0), (700.0, 1000.0)]):
        assert abs(lo - want[0]) < 1.0 and abs(hi - want[1]) < 1.0
    # the tails contribute no units: only the middle cells stand behind it
    assert out["unit"] == [[], list(range(EDGE, CELLS - EDGE)), []]


def test_two_shapes_down_one_street_pool_into_one_line():
    net = _Net({"a": _Shape(), "b": _Shape()})
    out = traffic.segments(net, _Model(net.shapes))

    # the second shape's kept cells pool onto the first shape's middle line;
    # its tail cells add nothing, so both tails stay unitless
    assert len(out["lines"]) == 3
    assert out["unit"] == [[], [*range(EDGE, CELLS - EDGE),
                               *range(CELLS + EDGE, 2 * CELLS - EDGE)], []]


def test_a_shape_of_nothing_but_tails_is_drawn_with_no_units():
    net = _Net({"a": _Shape(300.0, 3)})
    out = traffic.segments(net, _Model(net.shapes))

    # every cell is within TERMINUS of an end, so nothing stands behind the
    # line: it is still drawn, grey, at both ends
    assert len(out["lines"]) == 1
    assert out["unit"] == [[]]
    pts = _xy(out["lines"][0])
    assert abs(pts[-1][0] - 300.0) < 1.0


class _SlowLayer:
    def __init__(self, mean, weights):
        self._mean = np.array(mean, dtype=float)
        self._w = np.array(weights, dtype=float)

    def read(self, now):
        return self._mean, self._w


class _PaceLayer:
    """Pace as `reading` reads it: the layer itself answers the blended
    means, its `cs` the slow (mean, weights) pair."""

    def __init__(self, pace, weights):
        self._mean = np.array(pace, dtype=float)
        self.cs = _SlowLayer(pace, weights)

    def read(self, now, slot=0):
        return self._mean


class _StubModel:
    def __init__(self, pace, weights):
        self.pace = _PaceLayer(pace, weights)

    def slot(self, now):
        return 0


def test_a_line_with_no_units_reads_null_and_the_floor_is_the_default():
    pool = traffic.Pool([[], [0, 1]])
    # empty group stays aligned and null; the other's weight is exactly the
    # floor (2.0), so it colours under the default CONFIDENCE
    got = traffic.reading(_StubModel([2.0, 2.0], [1.9, 0.1]), pool, 0)
    assert got["ratio"] == [None, 2.0]

    # just under the floor: null again, no explicit floor passed
    got = traffic.reading(_StubModel([2.0, 2.0], [1.0, 0.9]), pool, 0)
    assert got["ratio"] == [None, None]
