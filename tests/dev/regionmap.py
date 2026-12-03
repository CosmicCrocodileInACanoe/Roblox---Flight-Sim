# Render tests/dev/regionmap.luau output into one PNG per region (hillshaded heights).
import sys, numpy as np
from PIL import Image, ImageDraw
out = sys.argv[2]
lines = open(sys.argv[1]).read().split("\n")
i = 0
while i < len(lines):
    f = lines[i].split()
    if f and f[0] == "REGION":
        rid = f[1]; minX, maxX, minZ, maxZ, N = map(float, f[2:7]); N = int(N)
        H = np.array([[float(v) for v in lines[i + 1 + j].split()] for j in range(N)])
        i += 1 + N
        marks = []
        while i < len(lines) and lines[i].split() and lines[i].split()[0] in ("RWY", "TERM", "CITY"):
            marks.append(lines[i].split()); i += 1
        gx = np.gradient(H, axis=1); gz = np.gradient(H, axis=0)
        shade = np.clip(1 + (gx + gz) / 400, 0.5, 1.4)
        img = np.zeros((N, N, 3))
        sea = H < 0
        t = np.clip(H / 5000, 0, 1)
        land = np.stack([90 + 150 * t, 140 + 100 * t, 70 + 170 * t], -1) * shade[..., None]
        img[:] = land
        img[sea] = [40, 90, 160]
        im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).resize((N * 3, N * 3), Image.NEAREST)
        d = ImageDraw.Draw(im)
        def px(x, z): return ((x - minX) / (maxX - minX) * N * 3, (z - minZ) / (maxZ - minZ) * N * 3)
        rw = [m for m in marks if m[0] == "RWY"]
        for k in range(0, len(rw), 2):
            d.line([px(float(rw[k][1]), float(rw[k][2])), px(float(rw[k+1][1]), float(rw[k+1][2]))], fill=(0, 0, 0), width=4)
        for m in marks:
            if m[0] == "TERM":
                x, z = px(float(m[1]), float(m[2])); d.ellipse([x-4, z-4, x+4, z+4], fill=(255, 0, 0))
            if m[0] == "CITY":
                x, z = px(float(m[1]), float(m[2])); r = float(m[3]) / (maxX - minX) * N * 3
                d.ellipse([x-r, z-r, x+r, z+r], outline=(255, 120, 0), width=2)
        d.text((5, 5), f"{rid} max {H.max():.0f}", fill=(255, 255, 255))
        im.save(f"{out}/region_{rid}.png")
    else:
        i += 1
