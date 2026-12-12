"""Yoru island generator: terrain heightmap + island roads -> world/terrain.bin, world/world.json.

If world/design/yoru_map.json exists (made with tools/terkepszerkeszto.html) the island
is built from it; otherwise from the procedural island below.
Run: python3 tools/worldgen/gen.py [preview.png]
     python3 tools/worldgen/gen.py --export-design out.json   (procedural island -> editor format)"""
import json, sys, math, os, base64
import numpy as np
from scipy import ndimage

X0, Z0, X1, Z1 = -1900.0, -2600.0, 2400.0, 1200.0
STEP = 8.0
NX = int((X1 - X0) / STEP) + 1
NZ = int((Z1 - Z0) / STEP) + 1
ZONE = (-300.0, -170.0, 820.0, 470.0)  # flat city/loop zone (x0, z0, x1, z1)
SEA_Z = 470.0

def hash2(ix, iz, seed):
    h = (ix * 374761393 + iz * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0

def vnoise(x, z, seed):
    ix = np.floor(x).astype(np.int64); iz = np.floor(z).astype(np.int64)
    fx = x - ix; fz = z - iz
    ux = fx * fx * (3 - 2 * fx); uz = fz * fz * (3 - 2 * fz)
    a = hash2(ix, iz, seed); b = hash2(ix + 1, iz, seed)
    c = hash2(ix, iz + 1, seed); d = hash2(ix + 1, iz + 1, seed)
    return (a + (b - a) * ux) * (1 - uz) + (c + (d - c) * ux) * uz

def fbm(x, z, period, octaves, seed):
    s = 0.0; amp = 1.0; tot = 0.0; f = 1.0 / period
    for o in range(octaves):
        s = s + amp * vnoise(x * f, z * f, seed + o * 17)
        tot += amp; amp *= 0.5; f *= 2.03
    return s / tot

def ridge(x, z, period, octaves, seed):
    s = 0.0; amp = 1.0; tot = 0.0; f = 1.0 / period
    for o in range(octaves):
        n = vnoise(x * f, z * f, seed + o * 31)
        s = s + amp * (1.0 - np.abs(n * 2 - 1)) ** 2
        tot += amp; amp *= 0.5; f *= 2.1
    return s / tot

def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

# Bays: centre, radii, angle (carved out of the island, warped like the coast)
BAYS = [((-1480, -420), 480, 220, 0.35), ((1990, -1000), 460, 210, -0.25), ((300, -2350), 420, 190, 0.05),
        ((1350, -2050), 340, 160, 0.75), ((-950, -2050), 300, 150, -0.7), ((-1150, 650), 280, 130, 0.8),
        ((1700, 480), 260, 120, -0.6)]
VOLCANO = (650.0, -1350.0, 260.0, 400.0)  # x, z, height, sigma
# South bay in front of the city (Tokyo Bay style): open sea south of SEA_Z between these x
BAY_X = (-520.0, 1080.0)

def fields(x, z, road_dist=None):
    """Returns (e, f_zone, H_low, H_full). e < 1 is land."""
    wx = x + 260 * (fbm(x, z, 950, 3, 71) - 0.5)
    wz = z + 260 * (fbm(x, z, 950, 3, 83) - 0.5)
    e = np.sqrt(((wx - 250) / 1580) ** 2 + ((wz + 560) / 1640) ** 2)
    e = e + (fbm(x, z, 420, 4, 5) - 0.5) * 0.32
    for (bx, bz), rx, rz, ang in BAYS:
        dx = wx - bx; dz2 = wz - bz
        u = dx * math.cos(ang) + dz2 * math.sin(ang); v = -dx * math.sin(ang) + dz2 * math.cos(ang)
        d = np.sqrt((u / rx) ** 2 + (v / rz) ** 2)
        e = e + np.clip(1 - d, 0, 1) ** 1.2 * 1.4
    # South bay: straight sea wall in front of the city, curving out to two peninsulas
    excess = np.maximum(np.abs(x - 260.0) - 560.0, 0.0)
    coastn = (fbm(x, z, 230, 3, 9) - 0.5) * 140 * smoothstep(0, 120, excess)
    sea_z = SEA_Z + 0.22 * excess ** 1.32 + coastn
    e = np.maximum(e, 1 + (z - sea_z) / 140)
    if road_dist is not None:
        # keep land under every road (coast hugs the coastal roads)
        e = np.minimum(e, 0.8 + road_dist / 260.0)
    zx = np.maximum(np.maximum(ZONE[0] - x, x - ZONE[2]), 0)
    zz = np.maximum(ZONE[1] - z, 0)
    dz = np.sqrt(zx * zx + zz * zz)
    inside = (x > ZONE[0]) & (x < ZONE[2]) & (z > ZONE[1])
    f_zone = np.where(inside, 0.0, smoothstep(0, 320, dz))
    inland = smoothstep(0.0, 0.07, 1 - e)
    mm = smoothstep(0.06, 0.45, 1 - e) * f_zone
    vx, vz, vh, vs = VOLCANO
    vd2 = (x - vx) ** 2 + (z - vz) ** 2
    volcano = vh * np.exp(-vd2 / (2 * vs * vs))
    west = np.exp(-(((x + 650) / 520) ** 2 + ((z + 1150) / 650) ** 2))
    low = 3.0 + mm * (70 * fbm(x, z, 1100, 2, 21) + 130 * west * ridge(x, z, 900, 2, 33)) + volcano * f_zone
    base = np.where(inside, 0.0, low * inland * f_zone + (1 - f_zone) * 0.0)
    H_low = base
    detail = mm * (28 * (fbm(x, z, 260, 3, 41) - 0.5) + 30 * west * (ridge(x, z, 300, 2, 51) - 0.4))
    detail = detail + volcano * f_zone * 0.12 * (ridge(x, z, 140, 2, 61) - 0.5)
    H_full = H_low + detail * inland
    sea = -2 - 22 * np.clip((e - 1) * 4, 0, 1)
    land = e < 1
    H_low = np.where(land, H_low, np.minimum(H_low, sea))
    H_full = np.where(land, H_full, sea)
    H_full = np.where(inside & (z < SEA_Z), 0.0, H_full)
    return e, f_zone, H_low, H_full

# --------------------------------------------------------------------------- roads
def catmull(points, closed=False, step=2.0):
    pts = [np.array(p, float) for p in points]
    n = len(pts); dense = []
    segs = n if closed else n - 1
    for i in range(segs):
        p0 = pts[(i - 1) % n] if (closed or i > 0) else pts[0]
        p1 = pts[i]; p2 = pts[(i + 1) % n]
        p3 = pts[(i + 2) % n] if (closed or i + 2 < n) else pts[n - 1]
        for k in range(24):
            t = k / 24; t2 = t * t; t3 = t2 * t
            q = 0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (3 * p1 - p0 - 3 * p2 + p3) * t3)
            dense.append(q)
    if not closed:
        dense.append(pts[-1])
    out = [dense[0]]; acc = 0.0
    for i in range(1, len(dense)):
        a = dense[i - 1].copy(); b = dense[i]
        seg = np.linalg.norm(b - a)
        while acc + seg >= step and seg > 1e-4:
            t = (step - acc) / seg
            a = a + (b - a) * t
            seg = np.linalg.norm(b - a)
            out.append(a.copy()); acc = 0.0
        acc += seg
    return np.array(out)

def switchbacks(a, b, legs, amp, jitter=0.15, seed=1):
    rng = np.random.default_rng(seed)
    a = np.array(a, float); b = np.array(b, float)
    d = b - a; L = np.linalg.norm(d); u = d / L; l = np.array([-u[1], u[0]])
    pts = [a]
    for k in range(1, legs):
        t = k / legs + rng.uniform(-jitter, jitter) / legs
        side = 1 if k % 2 else -1
        pts.append(a + u * L * t + l * amp * side * rng.uniform(0.75, 1.1))
    pts.append(b)
    return pts

ROADS = [
    dict(name="ring", mode=1, width=20, rails="barrier", lamps="sodium", pts=[
        (-246, 60), (-400, 0), (-640, -130), (-860, -360), (-990, -660), (-1010, -980),
        (-920, -1330), (-720, -1640), (-420, -1840), (-80, -1930), (250, -1900), (600, -1960),
        (950, -1880), (1240, -1660), (1450, -1370), (1540, -1040), (1490, -700), (1360, -400),
        (1150, -130), (950, 80), (800, 175), (762, 200)]),
    dict(name="central", mode=1, width=18, rails="barrier", lamps="sodium", pts=[
        (360, -114), (362, -260), (345, -430), (300, -620), (250, -820), (215, -1020), (230, -1230),
        (270, -1450), (260, -1660), (250, -1890)]),
    dict(name="touge_yoru", mode=0, width=9, rails="rail", lamps="touge", pts=None),
    dict(name="touge_nishi", mode=0, width=9, rails="rail", lamps="touge", pts=[
        (-1003, -900), (-900, -880), (-800, -930), (-720, -1000), (-640, -980), (-590, -1040),
        (-540, -1090), (-470, -1060), (-430, -1110), (-460, -1180), (-400, -1230), (-320, -1200),
        (-280, -1140), (-310, -1080), (-250, -1040), (-180, -1080), (-130, -1030), (-60, -1000),
        (40, -990), (130, -1010), (216, -1040)]),
    dict(name="seaside", mode=0, width=11, rails="rail", lamps="touge", pts=[
        (762, 380), (860, 420), (950, 520), (1040, 650), (1160, 730), (1290, 700), (1390, 590),
        (1460, 430), (1490, 240), (1470, 40), (1420, -180), (1380, -360)]),
    dict(name="west_coast", mode=0, width=11, rails="rail", lamps="touge", pts=[
        (-246, 330), (-360, 380), (-470, 480), (-580, 610), (-720, 680), (-860, 630), (-950, 500),
        (-1010, 300), (-1030, 80), (-990, -150), (-900, -350)]),
]

LOOP_PTS = [(0, 425), (180, 428), (360, 425), (540, 418), (700, 405), (745, 330), (750, 180), (745, 30),
            (700, -60), (560, -95), (360, -100), (180, -98), (0, -95), (-160, -90), (-225, -20), (-235, 180),
            (-228, 360), (-170, 418), (-80, 425)]

def snap_to_loop(pts):
    """Start roads that begin at the Wangan loop on its outer lane (ribbons overlap)."""
    loop = catmull(LOOP_PTS, True, 2.0)
    p0 = np.array(pts[0], float)
    d = np.linalg.norm(loop - p0, axis=1); i = int(np.argmin(d))
    if d[i] > 45:
        return pts
    t = loop[(i + 1) % len(loop)] - loop[i - 1]; t /= np.linalg.norm(t)
    n = np.array([-t[1], t[0]])
    if np.dot(n, p0 - loop[i]) < 0:
        n = -n
    a = loop[i] + n * 6.0
    return [tuple(a), tuple(loop[i] + n * 26.0)] + list(pts[1:])


def touge_yoru():
    # From the central highway up the volcano's west flank with hairpins, over the
    # saddle and down the east side to the ring.
    up = switchbacks((231, -1260), (520, -1360), 7, 70, seed=4)
    top = [(600, -1450), (690, -1500), (780, -1460)]
    down = switchbacks((850, -1400), (1530, -1150), 7, 80, seed=8)
    return up + top + down

def bilinear(H, x, z):
    fx = (x - X0) / STEP; fz = (z - Z0) / STEP
    ix = np.clip(np.floor(fx).astype(int), 0, NX - 2); iz = np.clip(np.floor(fz).astype(int), 0, NZ - 2)
    tx = fx - ix; tz = fz - iz
    return (H[iz, ix] * (1 - tx) * (1 - tz) + H[iz, ix + 1] * tx * (1 - tz)
            + H[iz + 1, ix] * (1 - tx) * tz + H[iz + 1, ix + 1] * tx * tz)

DESIGN_PATH = "world/design/yoru_map.json"
DX0, DZ0, DSTEP, DNX, DNZ = -1900.0, -2600.0, 16.0, 270, 239
ROAD_TYPES = {
    "autopalya": dict(mode=1, width=20, rails="barrier", lamps="sodium"),
    "hegyi": dict(mode=0, width=9, rails="rail", lamps="touge"),
    "parti": dict(mode=0, width=11, rails="rail", lamps="touge"),
}


def road_type(r):
    if r["mode"] == 1:
        return "autopalya"
    return "hegyi" if r["width"] < 10 else "parti"


def zone_weight(x, z):
    zx = np.maximum(np.maximum(ZONE[0] - x, x - ZONE[2]), 0)
    zz = np.maximum(ZONE[1] - z, 0)
    inside = (x > ZONE[0]) & (x < ZONE[2]) & (z > ZONE[1])
    return np.where(inside, 0.0, smoothstep(0, 320, np.sqrt(zx * zx + zz * zz))), inside


def load_design():
    if not os.path.exists(DESIGN_PATH):
        return None
    d = json.load(open(DESIGN_PATH))
    raw = base64.b64decode(d["heights"])
    h = np.frombuffer(raw, dtype="<i2").astype(np.float64).reshape(int(d["nz"]), int(d["nx"])) / 4.0
    roads = []
    for i, r in enumerate(d["roads"]):
        t = ROAD_TYPES.get(r.get("type", "parti"), ROAD_TYPES["parti"])
        pts = [tuple(map(float, p)) for p in r["pts"]]
        if len(pts) >= 2:
            roads.append(dict(name=r.get("name") or f"{r.get('type', 'ut')}_{i}", pts=pts, idx=i, **t))
    return dict(h=h, x0=float(d["x0"]), z0=float(d["z0"]), step=float(d["step"]), roads=roads,
                crossings=d.get("crossings", []))


def sample_grid(G, gx0, gz0, gstep, x, z):
    nz, nx = G.shape
    fx = np.clip((x - gx0) / gstep, 0, nx - 1.001); fz = np.clip((z - gz0) / gstep, 0, nz - 1.001)
    ix = fx.astype(int); iz = fz.astype(int); tx = fx - ix; tz = fz - iz
    return (G[iz, ix] * (1 - tx) * (1 - tz) + G[iz, ix + 1] * tx * (1 - tz)
            + G[iz + 1, ix] * (1 - tx) * tz + G[iz + 1, ix + 1] * tx * tz)


def resolve_roads(defs):
    """Control points -> splines. Expressways first; road ends snap onto the loop or
    exactly onto an earlier road so junctions always connect."""
    order = sorted(range(len(defs)), key=lambda i: 0 if defs[i]["mode"] == 1 else 1)
    loop = catmull(LOOP_PTS, True, 2.0)
    done = []
    for i in order:
        r = dict(defs[i])
        pts = [tuple(p) for p in r["pts"]]
        for end in (0, -1):
            p = np.array(pts[end], float)
            if np.min(np.linalg.norm(loop - p, axis=1)) < 45:
                pts = snap_to_loop(pts) if end == 0 else snap_to_loop(pts[::-1])[::-1]
                continue
            best = None
            for o in done:
                d = np.linalg.norm(o["sp"] - p, axis=1); j = int(np.argmin(d))
                if d[j] < 30 and (best is None or d[j] < best[0]):
                    best = (d[j], o["sp"][j])
            if best is not None:
                pts[end] = tuple(best[1])
        r["pts"] = pts
        r["sp"] = catmull(pts, False, 2.0)
        done.append(r)
    return done


CLEARANCE = 7.5
LANDING = 20.0     # level stretch of a joining road beyond the edge of the road it joins
JUNCTION_TOL = 0.15  # max height step allowed where roads meet (build fails above this)


def bridges(roads, overrides):
    """Where two roads (or one road with itself) cross away from their ends, one goes over
    the other on a bridge: heights are pushed apart to CLEARANCE and the deck span recorded."""
    from scipy.spatial import cKDTree
    for r in roads:
        r["bridges"] = []
    pts = []; owner = []
    for ri, r in enumerate(roads):
        n = len(r["s"])
        for i in range(n):
            pts.append((r["s"][i, 0], r["s"][i, 2])); owner.append((ri, i))
    tree = cKDTree(np.array(pts))
    pairs = tree.query_pairs(2.6)
    cand = []
    for a, b in pairs:
        ra, ia = owner[a]; rb, ib = owner[b]
        if ra == rb and abs(ia - ib) < 60:
            continue
        na, nb = len(roads[ra]["s"]), len(roads[rb]["s"])
        if min(ia, na - 1 - ia) < 15 or min(ib, nb - 1 - ib) < 15:
            continue  # a junction, not a crossing
        cand.append((np.hypot(pts[a][0] - pts[b][0], pts[a][1] - pts[b][1]), ra, ia, rb, ib))
    cand.sort()
    found = []
    for c in cand:
        p = roads[c[1]]["s"][c[2]]
        if any(np.hypot(p[0] - q[0], p[2] - q[2]) < 60 for q in found_pts(found, roads)):
            continue
        found.append(c)
    for _, ra, ia, rb, ib in found:
        A, B = roads[ra], roads[rb]
        ya, yb = A["s"][ia, 1], B["s"][ib, 1]
        px, pz = A["s"][ia, 0], A["s"][ia, 2]
        over = None
        for o in overrides:
            if np.hypot(float(o["x"]) - px, float(o["z"]) - pz) < 35:
                if A.get("idx") == o.get("over"):
                    over = "a"
                elif B.get("idx") == o.get("over"):
                    over = "b"
        if over is None:
            over = "a" if (ya > yb + 0.5 or (abs(ya - yb) <= 0.5 and A["width"] >= B["width"])) else "b"
        (U, iu, L, il) = (A, ia, B, ib) if over == "a" else (B, ib, A, ia)
        tu = tangent2(U["s"], iu); tl = tangent2(L["s"], il)
        sin = max(abs(tu[0] * tl[1] - tu[1] * tl[0]), 0.4)
        half = (L["width"] * 0.5 + 9.0) / sin
        dy = U["s"][iu, 1] - L["s"][il, 1]
        need = max(CLEARANCE - dy, 0.0)
        down = min(need * 0.35, max(L["s"][il, 1] - 1.0, 0.0))
        up = need - down
        bump(U, iu, up, half)
        bump(L, il, -down, L["width"] * 0.5 + 6.0)
        span = int(np.ceil(half / 2.0))
        U["bridges"].append((max(iu - span, 0), min(iu + span, len(U["s"]) - 1), roads.index(L)))
        print(f"  híd: {U['name']} a {L['name']} fölött ({px:.0f},{pz:.0f}) emelés {up:.1f} m, bevágás {down:.1f} m, fesztáv {half * 2:.0f} m")


def found_pts(found, roads):
    return [roads[c[1]]["s"][c[2]] for c in found]


def host_y(o, x, z):
    """(distance, height) of road o's centreline at the point nearest to (x, z),
    interpolated along the segment so it changes smoothly."""
    hs = o["s"]
    d = np.hypot(hs[:, 0] - x, hs[:, 2] - z)
    j = int(np.argmin(d))
    best = (float(d[j]), float(hs[j, 1]))
    for k in (j - 1, j + 1):
        if 0 <= k < len(hs):
            a = hs[min(j, k)]; b = hs[max(j, k)]
            ab = np.array([b[0] - a[0], b[2] - a[2]]); ap = np.array([x - a[0], z - a[2]])
            t = float(np.clip(ap @ ab / (ab @ ab + 1e-9), 0, 1))
            q = np.array([a[0] + ab[0] * t, a[2] + ab[1] * t])
            dd = float(np.hypot(q[0] - x, q[1] - z))
            if dd < best[0]:
                best = (dd, float(a[1] + (b[1] - a[1]) * t))
    return best


def tangent2(s, i):
    a = s[max(i - 3, 0)]; b = s[min(i + 3, len(s) - 1)]
    t = np.array([b[0] - a[0], b[2] - a[2]]); return t / (np.linalg.norm(t) + 1e-9)


def bump(r, i, amount, plateau):
    """Raise (or lower) a road around sample i with smooth ramps within its grade limit."""
    if abs(amount) < 0.01:
        return
    ramp = max(30.0, math.pi / 2 * abs(amount) / (0.7 * r["glim"]))
    n = len(r["s"])
    d = np.abs(np.arange(n) - i) * 2.0
    w = np.where(d <= plateau, 1.0, np.where(d < plateau + ramp, 0.5 * (1 + np.cos(np.pi * (d - plateau) / ramp)), 0.0))
    r["s"][:, 1] = r["s"][:, 1] + amount * w


def export_design(path):
    xs = X0 + np.arange(NX) * STEP; zs = Z0 + np.arange(NZ) * STEP
    X, Z = np.meshgrid(xs, zs)
    defs = [dict(r, pts=r["pts"] or touge_yoru()) for r in ROADS]
    rmask = np.ones(X.shape, bool)
    for r in resolve_roads(defs):
        sp = r["sp"]
        rmask[np.round((sp[:, 1] - Z0) / STEP).astype(int), np.round((sp[:, 0] - X0) / STEP).astype(int)] = False
    rdist = ndimage.distance_transform_edt(rmask, sampling=STEP)
    _, _, _, Hf = fields(X, Z, rdist)
    dx = DX0 + np.arange(DNX) * DSTEP; dz = DZ0 + np.arange(DNZ) * DSTEP
    DXg, DZg = np.meshgrid(dx, dz)
    h = bilinear(Hf, DXg, DZg)
    q = np.clip(np.round(h * 4), -32000, 32000).astype("<i2")
    out = {"version": 1, "x0": DX0, "z0": DZ0, "step": DSTEP, "nx": DNX, "nz": DNZ,
           "heights": base64.b64encode(q.tobytes()).decode(),
           "roads": [{"name": r["name"], "type": road_type(r), "pts": [[round(float(a), 1), round(float(b), 1)] for a, b in r["pts"]]} for r in defs]}
    json.dump(out, open(path, "w"), separators=(",", ":"))
    print("design exported", path)


def main(preview=None):
    xs = X0 + np.arange(NX) * STEP; zs = Z0 + np.arange(NZ) * STEP
    X, Z = np.meshgrid(xs, zs)
    design = load_design()
    defs = design["roads"] if design else [dict(r, pts=r["pts"] or touge_yoru()) for r in ROADS]
    resolved = resolve_roads(defs)
    rmask = np.ones(X.shape, bool)
    for r in resolved:
        sp = r["sp"]
        ix = np.clip(np.round((sp[:, 0] - X0) / STEP).astype(int), 0, NX - 1)
        iz = np.clip(np.round((sp[:, 1] - Z0) / STEP).astype(int), 0, NZ - 1)
        rmask[iz, ix] = False
    rdist = ndimage.distance_transform_edt(rmask, sampling=STEP)
    if design:
        fz, inside = zone_weight(X, Z)
        hb = sample_grid(design["h"], design["x0"], design["z0"], design["step"], X, Z)
        # roads always stand on land
        hb = np.where(rdist < 40, np.maximum(hb, (1.5 - np.maximum(rdist - 20, 0) * 0.2) * np.clip(fz * 3, 0, 1)), hb)
        hb = np.where(inside & (Z < SEA_Z), 0.0, hb)
        Hl = ndimage.gaussian_filter(hb, 3.0)
        Hl = np.where(inside & (Z < SEA_Z), 0.0, Hl)
        land = hb > 0.5
        detail = (fbm(X, Z, 240, 3, 41) - 0.5) * np.clip(hb / 50, 0, 1) * 12 + (fbm(X, Z, 70, 2, 43) - 0.5) * np.clip(hb / 30, 0, 1) * 3
        Hf = np.where(land & ~(inside & (Z < SEA_Z)), hb + detail * fz, hb)
    else:
        e, fz, Hl, Hf = fields(X, Z, rdist)
    roads = []
    for r in resolved:
        s = r["sp"]
        y = bilinear(Hl, s[:, 0], s[:, 1])
        # smooth along the road then limit the grade
        k = 15
        ker = np.ones(2 * k + 1) / (2 * k + 1)
        ypad = np.concatenate([np.full(k, y[0]), y, np.full(k, y[-1])])
        y = np.convolve(ypad, ker, "valid")
        # endpoints inside the flat zone sit on y=0
        zf = bilinear(fz, s[:, 0], s[:, 1])
        y = y * np.clip(zf * 3, 0, 1)
        # Junctions: where a road end joins an earlier road, the joining road runs level
        # with that road for LANDING metres beyond its edge (also along shallow merges),
        # so the junction is one flat surface; the grade limit then ramps it away.
        fixed = {}
        for end in (0, len(s) - 1):
            host = None
            for o in roads:
                d = np.hypot(o["s"][:, 0] - s[end, 0], o["s"][:, 2] - s[end, 1])
                if d.min() < o["width"] * 0.5 + 12 and (host is None or d.min() < host[1]):
                    host = (o, d.min())
            if host is None:
                continue
            o = host[0]
            reach = o["width"] * 0.5 + LANDING
            step = 1 if end == 0 else -1
            i = end
            while 0 <= i < len(s):
                dj, yj = host_y(o, s[i, 0], s[i, 1])
                if dj > reach:
                    break
                fixed[i] = yj
                i += step
        g = (0.11 if r["mode"] == 0 else 0.07) * 2.0
        r["glim"] = g / 2.0
        for _ in range(3):
            for i, v in fixed.items():
                y[i] = v
            for i in range(1, len(y)):
                if i not in fixed:
                    y[i] = np.clip(y[i], y[i - 1] - g, y[i - 1] + g)
            for i in range(len(y) - 2, -1, -1):
                if i not in fixed:
                    y[i] = np.clip(y[i], y[i + 1] - g, y[i + 1] + g)
        for i, v in fixed.items():
            y[i] = v
        if fixed:
            free = np.ones(len(y), bool); free[list(fixed)] = False
            for _ in range(6):
                ys = y.copy()
                ys[1:-1] = (y[:-2] + y[1:-1] * 2 + y[2:]) / 4
                y = np.where(free, ys, y)
            for i in range(1, len(y)):
                if free[i]:
                    y[i] = np.clip(y[i], y[i - 1] - g, y[i - 1] + g)
            for i in range(len(y) - 2, -1, -1):
                if free[i]:
                    y[i] = np.clip(y[i], y[i + 1] - g, y[i + 1] + g)
        y = np.where(zf * 3 < 1, y, np.maximum(y, 1.2))
        r["s"] = np.column_stack([s[:, 0], y, s[:, 1]])
        roads.append(r)
    bridges(roads, design["crossings"] if design else [])
    # Stamp roads into the terrain (bridge decks are left out: the ground follows the road below)
    road_h = np.full(Hf.shape, np.nan); road_w = np.zeros(Hf.shape)
    mask = np.ones(Hf.shape, bool)
    for r in roads:
        s = r["s"]
        ix = np.round((s[:, 0] - X0) / STEP).astype(int); iz = np.round((s[:, 2] - Z0) / STEP).astype(int)
        ok = (ix >= 0) & (ix < NX) & (iz >= 0) & (iz < NZ)
        for b in r["bridges"]:
            ok[b[0]:b[1] + 1] = False
        mask[iz[ok], ix[ok]] = False
        cur = np.where(np.isnan(road_h[iz[ok], ix[ok]]), np.inf, road_h[iz[ok], ix[ok]])
        road_h[iz[ok], ix[ok]] = np.inf
        np.minimum.at(road_h, (iz[ok], ix[ok]), np.minimum(cur, s[ok, 1]))
        road_w[iz[ok], ix[ok]] = np.maximum(road_w[iz[ok], ix[ok]], r["width"] * 0.5)
    # lowest road height around each road cell (conservative: ground never above the road)
    rfill = np.where(np.isnan(road_h), np.inf, road_h)
    rmin = ndimage.minimum_filter(rfill, size=3)
    road_h = np.where(np.isnan(road_h), np.nan, np.where(np.isinf(rmin), road_h, rmin))
    dist, (ii, jj) = ndimage.distance_transform_edt(mask, sampling=STEP, return_indices=True)
    rh = road_h[ii, jj]; hw = road_w[ii, jj]
    # Roads cut and fill: within the shoulder the ground sits just under the road,
    # beyond it the terrain may rise or fall at most SLOPE per metre (cuttings/embankments).
    SLOPE = 0.5
    dd = np.maximum(dist - hw - 6.0, 0.0)
    lo = rh - 0.35 - SLOPE * dd
    hi = rh - 0.35 + SLOPE * dd
    Hc = np.clip(Hf, lo, hi)
    # Smooth the cut/fill slopes (removes the stair steps of the 8 m grid), then make
    # sure the ground under every road stays just below its surface.
    near_rd = dist < hw + 60.0
    Hs = ndimage.gaussian_filter(np.where(np.isnan(Hc), Hf, Hc), 1.2)
    Hc = np.where(near_rd & ~np.isnan(rh), Hs, Hc)
    on_rd = (dist <= hw + 11.5) & ~np.isnan(rh)
    Hc = np.where(on_rd, np.minimum(Hc, rh - 0.3), Hc)
    Hc = np.where(on_rd & (dist <= hw + 2.0), rh - 0.35, Hc)
    zw = smoothstep(0.0, 0.15, fz)
    H = Hf * (1 - zw) + Hc * zw
    H = np.where(np.isnan(H), Hf, H)
    H = np.where(on_rd & (fz > 0.0), np.minimum(H, rh - 0.3), H).astype(np.float32)
    H.tofile("world/terrain.bin")
    # Beach mask (vertex colour): land within ~30 m of the sea, low, outside the flat zone
    sea_m = H < -0.3
    dsea = ndimage.distance_transform_edt(~sea_m, sampling=STEP)
    inside = (X > ZONE[0]) & (X < ZONE[2]) & (Z > ZONE[1]) & (Z < SEA_Z + 5)
    beach = (1 - smoothstep(12, 30, dsea)) * (1 - smoothstep(3.0, 5.0, H)) * (~sea_m) * (~inside)
    (np.clip(beach, 0, 1) * 255).astype(np.uint8).tofile("world/beach.bin")
    land_frac = float((H > 0).mean())
    info = {"x0": X0, "z0": Z0, "step": STEP, "nx": NX, "nz": NZ, "volcano": list(VOLCANO), "roads": []}
    for r in roads:
        s = r["s"]
        info["roads"].append({"name": r["name"], "mode": r["mode"], "width": r["width"], "rails": r["rails"],
                              "lamps": r["lamps"], "pts": [round(float(v), 2) for v in s.flatten()],
                              "bridges": [[int(b[0]), int(b[1]), int(b[2])] for b in r["bridges"]]})
        under = bilinear(H.astype(float), s[:, 0], s[:, 2])
        for b in r["bridges"]:
            under[b[0]:b[1] + 1] = -1e9
        grade = np.abs(np.diff(s[:, 1])) / 2.0
        print(f"{r['name']:12s} len {len(s)*2:6.0f} m  y {s[:,1].min():6.1f}..{s[:,1].max():6.1f}  max grade {grade.max():.3f}  min terr-under {np.min(s[:,1]-under):.2f}  sea pts {(bilinear(Hf,s[:,0],s[:,2])<0).sum()}")
    bad = check_junctions(roads)
    json.dump(info, open("world/world.json", "w"), separators=(",", ":"))
    if bad:
        print(f"JUNCTION CHECK FAILED: {bad} junction(s) with a step above {JUNCTION_TOL} m")
        sys.exit(1)
    print("grid", NX, NZ, "land", land_frac, "max h", H.max())
    if preview:
        render(H, roads, preview)

def check_junctions(roads):
    """Every road end that meets another road must be level with it out to its edge + 8 m."""
    bad = 0
    for ri, r in enumerate(roads):
        s = r["s"]
        for end in (0, len(s) - 1):
            for oi, o in enumerate(roads):
                if oi == ri:
                    continue
                d0 = np.hypot(o["s"][:, 0] - s[end, 0], o["s"][:, 2] - s[end, 2])
                if d0.min() > o["width"] * 0.5 + 12:
                    continue
                step = 1 if end == 0 else -1
                worst = 0.0
                i = end
                while 0 <= i < len(s):
                    dj, yj = host_y(o, s[i, 0], s[i, 2])
                    if dj > o["width"] * 0.5 + 8.0:
                        break
                    worst = max(worst, abs(s[i, 1] - yj))
                    i += step
                ok = worst <= JUNCTION_TOL
                bad += 0 if ok else 1
                print(f"junction {r['name']}[{'start' if end == 0 else 'end'}] -> {o['name']}: max step {worst:.2f} m {'ok' if ok else 'FAIL'}")
    return bad


def render(H, roads, path):
    from PIL import Image, ImageDraw
    img = np.zeros(H.shape + (3,), np.float32)
    sea = H <= -0.3
    depth = np.clip(-H / 25, 0, 1)
    img[sea] = (np.array([0.10, 0.32, 0.45]) * (1 - depth[sea, None]) + np.array([0.03, 0.12, 0.25]) * depth[sea, None])
    t = np.clip(H / 260, 0, 1)
    gy, gx = np.gradient(H, STEP)
    shade = np.clip(1 - (gx * 0.6 - gy * 0.6) * 1.2, 0.4, 1.4)
    col = np.where((H < 3)[..., None], np.array([0.75, 0.7, 0.5]),
          np.where((t < 0.35)[..., None], np.array([0.25, 0.45, 0.2]) * (1 - t[..., None]) + np.array([0.3, 0.35, 0.2]) * t[..., None],
          np.where((t < 0.75)[..., None], np.array([0.42, 0.38, 0.3]), np.array([0.92, 0.92, 0.95]))))
    img[~sea] = (col * shade[..., None])[~sea]
    im = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))
    sc = 0.5
    im = im.resize((int(NX * sc * 2), int(NZ * sc * 2)), Image.BILINEAR)
    d = ImageDraw.Draw(im)
    def P(x, z): return ((x - X0) / STEP * sc * 2, (z - Z0) / STEP * sc * 2)
    # city zone + loop placeholder
    d.rectangle([P(0, 0), P(360, 360)], outline=(255, 120, 200), width=2)
    d.rectangle([P(-235, -100), P(750, 428)], outline=(255, 220, 120), width=1)
    for r in roads:
        s = r["s"]; c = (255, 200, 40) if r["mode"] == 1 else (255, 255, 255)
        d.line([P(p[0], p[2]) for p in s], fill=c, width=3 if r["mode"] == 1 else 2)
    im.save(path)

if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--export-design":
        export_design(sys.argv[2])
    else:
        main(sys.argv[1] if len(sys.argv) > 1 else None)
