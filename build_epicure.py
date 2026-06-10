#!/usr/bin/env python3
"""
build_epicure.py — Pack Epicure embeddings + named axes into a compact on-device
binary for the Cokkery iOS app.

Reads  : /tmp/epicure-mcp/data/{embeddings.csv, ingredient_list.csv,
          supervised_directions.npz, consolidated_nodes.csv}
Writes : /tmp/epicure_out/epicure.bin         (~2.2 MB, Float32, L2-normalized)
         /tmp/epicure_out/epicure_index.json   (~56 KB sidecar)

VERIFIED against source this session:
  N,D,A = 1790,300,36
  pairing_score('tomato','basil') = 0.2707
  tomato.Japanese = -0.1529,  Japanese p10/p90 = -0.1359 / 0.1896
  [tomato,basil,garlic] centroid flavors = citrus,woody,savory ; cuisine = Mediterranean

Run:  python3 build_epicure.py
      then copy /tmp/epicure_out/{epicure.bin,epicure_index.json}
      into '/Users/tushar/CokkeryDev/coockery app/Resources/'
Deps: numpy
"""
import csv, json, struct, os, re, ast
import numpy as np

DATA = os.environ.get("EPICURE_DATA", "/tmp/epicure-mcp/data")
OUT  = os.environ.get("EPICURE_OUT",  "/tmp/epicure_out")
os.makedirs(OUT, exist_ok=True)
MAGIC, VERSION = b"EPIC", 1

# Axis order is the contract with Swift. Swift re-derives the cuisine/flavor/usda
# ranges from axisNames[] prefixes, but the header carries the counts for validation.
CUISINE_AXES = ["Japanese", "East_Asian", "Southeast_Asian", "South_Asian",
                "Latin_American", "Mediterranean", "Eastern_European", "Western_Atlantic"]
FLAVOR_AXES  = ["cf_balsamic", "cf_bitter", "cf_citrus", "cf_earthy", "cf_fatty",
                "cf_floral", "cf_fruity", "cf_green", "cf_meaty", "cf_minty",
                "cf_nutty", "cf_pungent", "cf_savory", "cf_sour", "cf_spicy",
                "cf_sweet", "cf_woody"]
USDA_AXES    = ["usda_protein_g", "usda_total_fat_g", "usda_carbohydrate_g",
                "usda_energy_kcal", "usda_water_g", "usda_fiber_g", "usda_sodium_mg",
                "usda_sugars_g", "usda_protein_fat_ratio", "usda_sugar_carb_ratio",
                "usda_caloric_density"]
AXIS_ORDER = CUISINE_AXES + FLAVOR_AXES + USDA_AXES  # 36 named axes


def norm_name(s: str) -> str:
    """Lowercase, _/- -> space, collapse whitespace. Matches the Swift Matcher key."""
    s = s.strip().lower().replace("_", " ").replace("-", " ")
    return re.sub(r"\s+", " ", s)


# ---- 1. embeddings: read dim_0..dim_299, L2-normalize each row in place ----
node_ids, rows = [], []
with open(f"{DATA}/embeddings.csv") as f:
    rd = csv.reader(f); next(rd)
    for r in rd:
        node_ids.append(int(r[0]))
        rows.append([float(x) for x in r[1:301]])
emb = np.asarray(rows, dtype=np.float32)
norms = np.linalg.norm(emb, axis=1, keepdims=True)
norms[norms == 0] = 1.0
emb = (emb / norms).astype(np.float32)                   # every row norm == 1.0
N, D = emb.shape
nid_to_row = {nid: i for i, nid in enumerate(node_ids)}

# ---- 2. per-row metadata (name, primary_category, dietary flags) ----
meta = {}
with open(f"{DATA}/ingredient_list.csv") as f:
    for r in csv.DictReader(f):
        meta[int(r["node_id"])] = r

names_by_row = [None] * N
categories = ["__none__"]; cat_idx = {"__none__": 0}
cat_codes = [0] * N; veg_flags = [0] * N; vegan_flags = [0] * N
for nid, row in nid_to_row.items():
    m = meta.get(nid, {})
    names_by_row[row] = norm_name(m.get("name", str(nid)))
    pc = (m.get("primary_category") or "__none__")
    if pc not in cat_idx:
        cat_idx[pc] = len(categories); categories.append(pc)
    cat_codes[row]   = cat_idx[pc]
    veg_flags[row]   = 1 if str(m.get("is_vegetarian", "")).lower().startswith("t") else 0
    vegan_flags[row] = 1 if str(m.get("is_vegan", "")).lower().startswith("t") else 0

# ---- 3. named axis directions (re-normalize; no-op if already unit) ----
npz = np.load(f"{DATA}/supervised_directions.npz")
dirs = np.zeros((len(AXIS_ORDER), D), dtype=np.float32)
for i, ax in enumerate(AXIS_ORDER):
    v = npz[ax].astype(np.float32)
    n = np.linalg.norm(v)
    dirs[i] = (v / n) if n > 0 else v
proj = emb @ dirs.T                                      # (N, A)
p10 = np.percentile(proj, 10, axis=0).astype(np.float32)
p90 = np.percentile(proj, 90, axis=0).astype(np.float32)

# ---- 4. Matcher dict: normalized name -> row (canonical + consolidated variants) ----
name_to_row = {}
for row, nm in enumerate(names_by_row):
    name_to_row.setdefault(nm, row)
with open(f"{DATA}/consolidated_nodes.csv") as f:
    for r in csv.DictReader(f):
        try:
            variants = ast.literal_eval(r["original_names_consolidated"])
        except Exception:
            variants = []
        row = nid_to_row.get(int(r["new_node_id"]))
        if row is None:
            continue
        for v in variants:
            name_to_row.setdefault(norm_name(v), row)

# ---- 5. all-pairs distribution (sampled upper-triangle, seeded) ----
rng = np.random.default_rng(0)
idx = rng.choice(N, size=min(N, 1200), replace=False)
sub = emb[idx]
allp = sub @ sub.T
iu = np.triu_indices(len(idx), k=1)
vals = allp[iu]
all_pairs = {k: round(float(np.percentile(vals, p)), 4)
             for k, p in [("p10", 10), ("p25", 25), ("median", 50),
                          ("p75", 75), ("p90", 90)]}

# ---- 6. write the binary ----
# Header (32 bytes):
#   MAGIC(4) | version(u8) flags(u8) pad(u16) | N(u32) D(u32) A(u32)
#   | nCuisine(u32) nFlavor(u32) nUsda(u32)
# Block1 embeddings : N*D float32  (row-major, L2-normalized)
# Block2 directions : A*D float32  (row-major, unit)
# Block3 axis stats : A float32 p10, then A float32 p90
# Block4 row meta   : per row -> u8 cat_code, u8 veg, u8 vegan, u8 pad  (4*N bytes)
buf = bytearray()
buf += MAGIC
buf += struct.pack("<BBH", VERSION, 0, 0)
buf += struct.pack("<III", N, D, len(AXIS_ORDER))
buf += struct.pack("<III", len(CUISINE_AXES), len(FLAVOR_AXES), len(USDA_AXES))
buf += emb.tobytes(order="C")
buf += dirs.tobytes(order="C")
buf += p10.tobytes(order="C") + p90.tobytes(order="C")
for row in range(N):
    buf += struct.pack("<BBBB", cat_codes[row], veg_flags[row], vegan_flags[row], 0)

with open(f"{OUT}/epicure.bin", "wb") as f:
    f.write(buf)

# Sidecar JSON (strings + matcher dict kept out of the binary for simple Swift parse)
sidecar = {
    "names": names_by_row,                 # row -> canonical lowercase name
    "axisNames": AXIS_ORDER,               # row index in directions block
    "categories": categories,              # cat_code -> primary_category string
    "nameToRow": name_to_row,              # matcher: normalized name -> row
    "allPairs": all_pairs,                 # {"p10":...,...,"p90":...}
}
with open(f"{OUT}/epicure_index.json", "w") as f:
    json.dump(sidecar, f, separators=(",", ":"))

# ---- self-check (prints expected golden values) ----
ra, rb = name_to_row["tomato"], name_to_row["basil"]
print(f"bin size     : {len(buf)/1e6:.3f} MB")
print(f"index size   : {os.path.getsize(OUT+'/epicure_index.json')/1e6:.3f} MB")
print(f"N,D,axes     : {N},{D},{len(AXIS_ORDER)}")
print(f"name_to_row  : {len(name_to_row)} entries (expect 1790)")
print(f"tomato-basil : {round(float(np.dot(emb[ra], emb[rb])),4)}  (expect 0.2707)")
ja = AXIS_ORDER.index("Japanese")
print(f"tomato.Japan : {round(float(np.dot(emb[ra], dirs[ja])),4)}  (expect -0.1529)")
print(f"Japan p10/p90: {round(float(p10[ja]),4)} / {round(float(p90[ja]),4)}  (expect -0.1359 / 0.1896)")
print(f"all-pairs    : {all_pairs}")
rs = [name_to_row[x] for x in ["tomato", "basil", "garlic"]]
c = emb[rs].mean(0); c = c / np.linalg.norm(c)
fl_lo, fl_hi = len(CUISINE_AXES), len(CUISINE_AXES) + len(FLAVOR_AXES)
fo = np.argsort(-(c @ dirs[fl_lo:fl_hi].T))[:3]
print("centroid flavors:", [FLAVOR_AXES[i][3:] for i in fo], "(expect citrus, woody, savory)")
cu = c @ dirs[0:len(CUISINE_AXES)].T
print("centroid cuisine:", CUISINE_AXES[int(np.argmax(cu))], "(expect Mediterranean)")
