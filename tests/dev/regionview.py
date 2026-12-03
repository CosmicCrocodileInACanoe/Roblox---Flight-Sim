# Render a world region's part dump (tests/dev/worldbuild.luau with region_dump set) as
# an oblique aerial view. Usage: python3 tests/dev/regionview.py DUMP OUT.png cx cz ex ey ez
import sys, numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import render as R
parts = R.load(sys.argv[1])["R"]
cx, cz, ex, ey, ez = map(float, sys.argv[3:8])
# open sea under everything (the real sea tiles are huge mesh-scaled parts)
sea = ("block", "Sea", np.array([cx, -0.6, cz]), np.array([1.0, 0, 0]), np.array([0, 1.0, 0]), np.array([0, 0, 1.0]),
       np.array([90000.0, 1.0, 90000.0]), np.array([0.12, 0.31, 0.42]))
R.render([sea] + parts, ([ex, ey, ez], [cx, 0, cz]), sys.argv[2], W=900, H=560)
