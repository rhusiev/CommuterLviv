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

    # one simplified line the whole shape long, tails included: the line
    # does not stop 200 m short at either end
    assert len(out["lines"]) == 1
    pts = _xy(out["lines"][0])
    assert len(pts) == 2
    assert abs(pts[0][0]) < 1.0
    assert abs(pts[-1][0] - LENGTH) < 1.0
    # but the tails contribute no units: only the middle cells stand behind it
    assert out["unit"] == [list(range(EDGE, CELLS - EDGE))]


def test_two_shapes_down_one_street_pool_into_one_line():
    net = _Net({"a": _Shape(), "b": _Shape()})
    out = traffic.segments(net, _Model(net.shapes))

    # the second shape's kept cells pool onto the first shape's line
    assert len(out["lines"]) == 1
    assert out["unit"] == [[*range(EDGE, CELLS - EDGE),
                            *range(CELLS + EDGE, 2 * CELLS - EDGE)]]


def test_a_shape_of_nothing_but_tails_is_drawn_with_no_units():
    net = _Net({"a": _Shape(300.0, 3)})
    out = traffic.segments(net, _Model(net.shapes))

    # every cell is within TERMINUS of an end, so nothing stands behind the
    # line: it is still drawn, grey, at both ends
    assert len(out["lines"]) == 1
    assert out["unit"] == [[]]
    pts = _xy(out["lines"][0])
    assert abs(pts[-1][0] - 300.0) < 1.0
