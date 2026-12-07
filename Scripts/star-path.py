#!/usr/bin/env python3
"""Prints the outline of the Gemini star used in Resources/Art/gemini.svg.

Four concave sides meeting in rounded tips, in a 100x100 box. Each tip is a true
circular arc tangent to both sides, which plain SVG stroke rounding cannot give to a
shape that is also used as a clip path. Re-run this if the proportions need to change
and paste the result into the sheet.
"""
import math

CENTER = (50.0, 50.0)
DEPTH = 0.50        # how far the sides curve in (0.5523 would be quarter circles)
EXTENT = 42.0       # centre to the outermost point of a rounded tip
TIP_RADIUS = 2.0


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def blossom(points, t1, t2, t3):
    p0, p1, p2, p3 = points
    a, b, c = lerp(p0, p1, t1), lerp(p1, p2, t1), lerp(p2, p3, t1)
    return lerp(lerp(a, b, t2), lerp(b, c, t2), t3)


def trimmed(points, start, end):
    """The part of a cubic between two parameters, as a cubic."""
    return [blossom(points, start, start, start), blossom(points, start, start, end),
            blossom(points, start, end, end), blossom(points, end, end, end)]


def side(radius, trim):
    """The top-right side, tip to tip, cut short at both ends. Relative to the centre, y down."""
    full = [(0, -radius), (0, -radius + DEPTH * radius), (radius - DEPTH * radius, 0), (radius, 0)]
    return trimmed(full, trim, 1 - trim)


def tip(points):
    """Radius and outermost reach of the arc that rounds off the top tip."""
    start = points[0]
    dx, dy = points[1][0] - start[0], points[1][1] - start[1]
    length = math.hypot(dx, dy)
    normal = (-dy / length, dx / length)
    distance = -start[0] / normal[0]
    center_y = start[1] + distance * normal[1]
    return abs(distance), -(center_y - abs(distance)), center_y


def solve():
    """Finds the size and trim that give the wanted extent and tip radius."""
    trim = 0.1
    for _ in range(40):
        low, high = EXTENT, EXTENT * 2
        for _ in range(60):
            radius = (low + high) / 2
            _, reach, _ = tip(side(radius, trim))
            low, high = (low, radius) if reach > EXTENT else (radius, high)
        tip_radius, _, _ = tip(side(radius, trim))
        trim *= (TIP_RADIUS / tip_radius) ** 0.5
    return radius, trim


def quarter_turns(point, turns):
    x, y = point
    for _ in range(turns % 4):
        x, y = -y, x
    return (x, y)


def main():
    radius, trim = solve()
    base = side(radius, trim)
    tip_radius, _, center_y = tip(base)
    half_angle = math.atan2(abs(base[0][0]), abs(base[0][1] - center_y))
    handle = 4 / 3 * math.tan(half_angle / 2) * tip_radius

    def fmt(point):
        return f"{CENTER[0] + point[0]:.2f} {CENTER[1] + point[1]:.2f}"

    def unit(a, b):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        return (dx / length, dy / length)

    commands = []
    for turn in range(4):
        this = [quarter_turns(p, turn) for p in base]
        following = [quarter_turns(p, turn + 1) for p in base]
        if turn == 0:
            commands.append("M" + fmt(this[0]))
        commands.append("C" + " ".join(fmt(p) for p in this[1:]))
        # Round the tip between this side and the next.
        leaving = unit(this[2], this[3])
        arriving = unit(following[0], following[1])
        first = (this[3][0] + leaving[0] * handle, this[3][1] + leaving[1] * handle)
        second = (following[0][0] - arriving[0] * handle, following[0][1] - arriving[1] * handle)
        commands.append("C" + " ".join(fmt(p) for p in (first, second, following[0])))
    commands.append("Z")
    print(" ".join(commands))


if __name__ == "__main__":
    main()
