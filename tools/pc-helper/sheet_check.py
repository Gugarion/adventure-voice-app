"""Looks at one painted reference sheet (one character, three views side by side) and names the faults it is sure of.

    python sheet_check.py <picture> '{"sex": "woman"}'      -> {"faults": []}, or {"faults": null} when it could not be read

Each view is described alone with fixed answers, the code compares the descriptions, and a fault only counts when a closer
look at that spot agrees. Clothing colour is measured, not asked. The second argument holds what the picture was asked to
show, all of it optional: {"sex": "woman" | "man", "ears": "pointed" | "round", "ranged": "crossbow" | "bow" | "gun"}.

The vision model runs in Ollama on this PC; checker.py starts it and unloads the model. This needs Pillow and numpy, so it
runs in ComfyUI's own Python. The background is not looked at here: the app measures that itself (PictureCheckRules)."""
import base64
import io
import json
import sys
import urllib.request

import numpy as np
from PIL import Image

MODEL = "gemma4:12b"
URL = "http://127.0.0.1:11434/api/"
PATIENCE = 75   # seconds for one answer; the model sometimes hangs, a retry then answers in about one second
FAR = 5.5       # how far the clothes' colours must move between two views (Lab units) before the outfit is compared


# ---- the questions ----

def form(**fields):
    return {"type": "object", "required": ["evidence", *fields],
            "properties": {"evidence": {"type": "string"}, **{k: {"type": "string", "enum": v} for k, v in fields.items()}}}


FIGURE = ("""This picture shows one painted figure. Describe only what is painted, not what was intended.
- view: seen from the "front", "side" or "back"
- sex: does the face and body look like a "man" or a "woman"? "unclear" for an animal, a creature, a child or a figure seen from the back
- hair: hair colour: "black", "brown", "red", "blond", "white", "grey", "blue", "green", "bald", "none" = fur, feathers or scales only
- wings: "none", or the colour of most of the wings: "white", "blue", "black", "brown", "orange", "other"
- lower: "legs" = two legs, "fishtail" = a fish tail and no legs, "both" = legs and a fish tail
- tusks: "none"; "teeth" = two separate tusks of bone; "ring" = a closed ring, a loop, or one bar or hook across the mouth; "metal" = steel spikes
- top: main colour of the clothing on the chest, or on the back when seen from the back: "steel" = metal armour, "bare" = no clothing there, "cape" = a cape, cloak, hair or wings hide it
- feet: "bare" = naked feet or toes, "footwear" = boots, shoes or sandals, "hidden" = covered by a robe or outside the picture, "animal" = paws, hooves, claws or a tail""",
          form(view=["front", "side", "back"], sex=["man", "woman", "unclear"],
               hair=["black", "brown", "red", "blond", "white", "grey", "blue", "green", "bald", "none"],
               wings=["none", "white", "blue", "black", "brown", "orange", "other"], lower=["legs", "fishtail", "both"],
               tusks=["none", "teeth", "ring", "metal"],
               top=["red", "green", "blue", "brown", "black", "grey", "white", "purple", "yellow", "steel", "bare", "cape"],
               feet=["bare", "footwear", "hidden", "animal"]))
HEAD = ("""This is a close-up of one painted head. Describe only what is painted.
- top: "full" = hair covers the whole top of the head; "shaved" = bare skin on the skull, with one braid, tail or strip of hair growing from it; "bald" = bare skin and no hair at all; "other" = a helmet, hood, horns, fur, feathers or scales
- colour: the hair colour, "none" without hair""",
        form(top=["full", "shaved", "bald", "other"],
             colour=["black", "brown", "red", "blond", "white", "grey", "blue", "green", "none"]))
MOUTH = ("""This is a close-up of one painted face. Describe only what is painted at the mouth.
- count: how many tusks or big teeth stick out of the mouth: "none", "one", "two", "more"
- joined: do the tusks meet or cross in front of the face, so that they make one ring, loop or bar? "yes" or "no"
- material: "bone" = ivory, white or yellowish; "metal" = grey steel; "none"
- place: "corners" = each grows from a corner of the mouth or the lower jaw; "odd" = through a lip, a cheek, the chin or the nose; "none"
- object: something held in the mouth that is no tooth: "pipe" = a pipe, cigar, straw or flute; "other"; "none\"""",
         form(count=["none", "one", "two", "more"], joined=["yes", "no"], material=["bone", "metal", "none"],
              place=["corners", "odd", "none"], object=["none", "pipe", "other"]))
TAIL = ("""This picture shows one painted figure. Look only below the waist. Describe only what is painted.
- legs: "yes" = one or two legs with feet can be seen, "no" = none
- tail: "none"; "fish" = the tail of a mermaid or a fish, which ends in a wide flat fin; "animal" = the tail of a lizard, dragon, cat, wolf or other beast, which ends in a point or a tuft""",
        form(legs=["yes", "no"], tail=["none", "fish", "animal"]))
FEET = ("""This is a close-up of the feet of one painted figure. Describe only what is painted.
- feet: "bare" = naked skin and toes, "footwear" = boots, shoes or sandals, "unclear" = neither can be seen""",
        form(feet=["bare", "footwear", "unclear"]))
BRAID = ("""This picture shows one painted figure from the head to the waist. Look only at the head hair.
- braid: "yes" = a woven braid or plait can be seen, "no" = the hair can be seen and none of it is braided, "hidden" = a hood, helmet, cloak or the body could hide it, or there is no hair""",
         form(braid=["yes", "no", "hidden"]))
WHOLE = ("""This is a painted reference sheet: one character shown three times side by side. Describe only what is painted.
- figures: how many figures are painted in all, small ones, children and figures in the back included? Animals and statues don't count: "three", "fewer", "more"
- lettering: "yes" = there is painted writing: letters, words, a name or a signature; "no" = there is none""",
         form(figures=["three", "fewer", "more"], lettering=["yes", "no"]))
LETTERS = ("""This is a part of a painting. Describe only what is painted.
- writing: "yes" = there are letters that spell a word, a name, initials or a signature; "no" = there are none. An emblem, a drawing on a shield, embroidery, scratches and patterns are no writing""",
           form(writing=["yes", "no"]))
SEX = ("""This is a painted figure from the head to the waist. Describe only what is painted.
- sex: is this plainly a "man" or plainly a "woman"? A woman may be old, broad, muscular, stern or weathered, with a square jaw, short hair and work clothes: look for breasts under the clothes. A man may be slender, with a smooth face and long hair: look for a beard, stubble or a flat chest. "unclear" when the figure could be either""",
       form(sex=["man", "woman", "unclear"]))
EARS = ("""This is a close-up of one painted head. Look only at the ears.
- ears: "pointed" = an ear ends in a clear point, like an elf's; "round" = an ear can be seen and it is an ordinary human ear; "animal" = the ears of a beast; "hidden" = hair, a hood or a helmet covers them""",
        form(ears=["pointed", "round", "animal", "hidden"]))
RANGED = ("""This picture shows one painted figure. Look only for a weapon that shoots, in the hands, on the back or at the belt.
- weapon: "crossbow" = short bow arms fixed crosswise on a wooden stock with a trigger; "bow" = a plain bow with a string and no stock; "gun" = a rifle, shotgun, musket or pistol, a barrel without bow arms, or a pistol grip in a holster; "none" = none of these""",
          form(weapon=["crossbow", "bow", "gun", "none"]))
PAIR = "The two pictures show two views of what should be one and the same character, painted side by side on one sheet. "
SAME = {
    "sex": PAIR + "Answer different only if one is plainly a man and the other plainly a woman. A side view that is merely harder to read is the same.",
    "wings missing": PAIR + "Look only at the wings on the back. Answer different only if one has real wings and the other plainly has no wings at all. Folded wings seen from the side count as wings.",
    "wings colour": PAIR + "Look only at the wings. Answer different only if their main colour is plainly another colour.",
    "outfit": PAIR + "Look only at the main garment on the body. Answer different only if the same garment is plainly painted in another colour, such as a green tunic in one and a red tunic in the other. A cape, armour, straps, hair or lighting that covers or shades it is the same."}
TWO = form(answer=["same", "different"])


# ---- talking to the model ----

def post(path, body, timeout=PATIENCE):
    r = urllib.request.Request(URL + path, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(r, timeout=timeout) as a:
        return json.load(a)


def b64(im):
    f = io.BytesIO()
    im.save(f, "PNG")
    return base64.b64encode(f.getvalue()).decode()


class Eye:
    """Asks the questions about one picture and keeps every answer."""

    def __init__(self, log):
        self.log = log if log is not None else {}

    def ask(self, words, shape, ims):
        for _ in range(3):
            try:
                out = post("chat", {"model": MODEL, "stream": False, "think": False, "format": shape, "keep_alive": "2m",
                                    "options": {"temperature": 0, "num_ctx": 8192, "num_predict": 700},
                                    "messages": [{"role": "user", "content": words, "images": [b64(i) for i in ims]}]})
                return json.loads(out["message"]["content"])
            except (OSError, ValueError, KeyError):
                self.log["stalls"] = self.log.get("stalls", 0) + 1
        return None

    def look(self, key, question, im):
        a = self.ask(*question, [im])
        self.log.setdefault(key, []).append(a and {k: v for k, v in a.items() if k != "evidence"})
        return a

    def same(self, key, a, b):
        r = self.ask(SAME[key] + " First say in one sentence what you see.", TWO, [a, b])
        self.log.setdefault("same", []).append([key, r and r["answer"], r and r["evidence"][:160]])
        return r is None or r["answer"] == "same"


# ---- cutting the sheet up ----

def fit(im, box=900):
    k = min(box / im.width, box / im.height, 3)
    return im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))))


def small(im, box):
    im = im.copy()
    im.thumbnail((box, box))
    return im


def part(v, top, bottom):
    return v.crop((0, int(v.height * top), v.width, int(v.height * bottom)))


def figures(im):
    """The columns that hold paint, split at the plain background between figures; thirds when they can't be told apart."""
    px = im.convert("L").resize((300, 200)).load()
    top = sorted(px[x, y] for x in range(300) for y in range(8))
    base = top[len(top) // 2]
    busy = [sum(abs(px[x, y] - base) > 28 for y in range(12, 165)) > 4 for x in range(300)]
    runs, start = [], None
    for x, b in enumerate(busy + [False]):
        if b and start is None:
            start = x
        elif not b and start is not None:
            if x - start >= 18:
                runs.append((start, x))
            start = None
    if len(runs) != 3:
        runs = [(0, 100), (100, 200), (200, 300)]
    w, h = im.size
    return [im.crop((max(0, int((a - 6) / 300 * w)), 0, min(w, int((b + 6) / 300 * w)), h)) for a, b in runs]


def head(v, share):
    """The figure's head: the top part of the paint, cut to where the paint is."""
    px = v.convert("L").resize((100, 200)).load()
    base = sorted(px[x, y] for x in range(100) for y in range(4))[200]
    rows = [y for y in range(8, 200) if sum(abs(px[x, y] - base) > 28 for x in range(100)) > 3]
    y0 = rows[0] if rows else 0
    y1 = min(200, y0 + int(200 * share))
    cols = [x for x in range(100) if any(abs(px[x, y] - base) > 28 for y in range(y0, max(y0 + 1, y0 + int(200 * share * .7))))]
    x0, x1 = (min(cols), max(cols)) if cols else (0, 100)
    return v.crop((int(max(0, x0 - 6) / 100 * v.width), int(max(0, y0 - 4) / 200 * v.height),
                   int(min(100, x1 + 6) / 100 * v.width), int(y1 / 200 * v.height)))


# ---- measuring without the model ----

def lab(a):
    a = a / 255.0
    a = np.where(a > .04045, ((a + .055) / 1.055) ** 2.4, a / 12.92)
    x = a @ np.array([[.4124, .2126, .0193], [.3576, .7152, .1192], [.1805, .0722, .9505]]) / np.array([.9505, 1, 1.089])
    f = np.where(x > .008856, np.cbrt(x), 7.787 * x + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def clothes(v):
    """How the colours of the clothes' band are spread (a, b in steps of 4), backdrop and near-black left out."""
    p = lab(np.asarray(small(v, 500), float))
    back = np.median(np.concatenate([p[:10].reshape(-1, 3), p[:, :3].reshape(-1, 3), p[:, -3:].reshape(-1, 3)]), 0)
    m = np.linalg.norm(p - back, axis=-1) > 14
    rows = np.where(m.sum(1) > 6)[0]
    if len(rows) < 50:
        return None
    t, h = rows[0], rows[-1] - rows[0]
    q = p[t + int(.2 * h):t + int(.68 * h)][m[t + int(.2 * h):t + int(.68 * h)]]
    q = q[q[:, 0] > 14]
    g, _, _ = np.histogram2d(q[:, 1], q[:, 2], bins=32, range=[[-64, 64]] * 2)
    return g / g.sum() if g.sum() else None


CELL_A, CELL_B = np.meshgrid(np.arange(32) * 4 - 62, np.arange(32) * 4 - 62, indexing="ij")


def apart(g, h):
    """How far colour has to move to turn one spread into the other, in Lab units; the worst direction."""
    worst = 0
    for t in np.pi * np.arange(12) / 12:
        p = (CELL_A * np.cos(t) + CELL_B * np.sin(t)).ravel()
        o = np.argsort(p)
        worst = max(worst, float((np.abs(np.cumsum((g.ravel() - h.ravel())[o]))[:-1] * np.diff(p[o])).sum()))
    return worst


# ---- the rules ----

HAIR_NEAR = [{"grey", "black", "brown"}, {"white", "grey", "blond"}, {"red", "brown", "blond"}, {"blue", "black", "grey"}]
WING_NEAR = [{"other", "white"}, {"other", "blue", "black"}, {"other", "brown"}, {"other", "orange"}]


def differ(values, near):
    values = set(values)
    return len(values) > 1 and not any(values <= n for n in near)


def hair(heads, figs):
    """Do the close-ups of the heads disagree about the hair? A bald head's collar or hood is easily called hair, so a head
    that the first look calls bald never counts as covered."""
    if None in heads:
        return False
    tops, cols = [h["top"] for h in heads], [h["colour"] for h in heads]
    tops = ["unsure" if t == "full" and f["hair"] in ("bald", "none") else t for t, f in zip(tops, figs)]
    if "full" in tops and ("bald" in tops or "shaved" in tops):
        return True
    if figs[2]["view"] == "back" and tops[2] in ("bald", "shaved") and cols[2] == "none" and "none" not in cols[:2]:
        return True
    return differ([c for t, c in zip(tops, cols) if t == "full" and c != "none"], HAIR_NEAR)


def tusks(mouths):
    """Joined, of metal or in the wrong place. A pipe seen in one view explains a single odd thing in another."""
    mouths = [m for m in mouths if m]
    pipe = any(m["object"] == "pipe" for m in mouths)
    return any(m["count"] != "none" and m["object"] == "none" and not (pipe and m["count"] == "one") and
               (m["joined"] == "yes" or m["material"] == "metal" or m["place"] == "odd") for m in mouths)


def unlike(figs, key, skip):
    """Two views to compare: the first that shows it, and the first that disagrees with it."""
    ok = [i for i in range(3) if figs[i][key] not in skip]
    return next(((ok[0], i) for i in ok if figs[i][key] != figs[ok[0]][key]), None) if ok else None


def check(im, wants=None, log=None):
    im, wants = im.convert("RGB"), wants or {}
    eye = Eye(log)
    log = eye.log
    views = figures(im)
    figs = [eye.look("figs", FIGURE, small(v, 896)) for v in views]
    if None in figs:
        return None
    faces = [i for i in range(3) if figs[i]["view"] != "back"]
    faults = []

    def pair(q, two, crop=lambda v: v):
        if two and not eye.same(q, fit(crop(views[two[0]])), fit(crop(views[two[1]]))):
            faults.append({"wings missing": "wings", "wings colour": "wings"}.get(q, q))

    # the body
    for i, f in enumerate(figs):
        if f["lower"] == "both":
            t = eye.look("tail", TAIL, fit(views[i]))
            if t and t["legs"] == "yes" and t["tail"] == "fish":
                faults.append("legs+tail")
    if any(figs[i]["tusks"] in ("ring", "metal") for i in faces) and tusks([eye.look("mouths", MOUTH, fit(head(views[i], .17))) for i in faces]):
        faults.append("tusks")
    if {"man", "woman"} <= {figs[i]["sex"] for i in faces}:
        pair("sex", unlike(figs, "sex", ("unclear",)), lambda v: part(v, 0, .5))
    wings = [f["wings"] for f in figs]
    if "none" in wings and set(wings) != {"none"}:
        pair("wings missing", unlike(figs, "wings", ()))
    elif differ(wings, WING_NEAR):
        pair("wings colour", unlike(figs, "wings", ()))

    # the hair
    if hair([eye.look("heads", HEAD, fit(head(v, .22))) for v in views], figs):
        faults.append("hair")
    if any(f["hair"] not in ("none", "bald") for f in figs):
        b = [(eye.look("braids", BRAID, fit(part(v, 0, .55))) or {"braid": "hidden"})["braid"] for v in views]
        if "yes" in b and [x for x, f in zip(b, figs) if f["view"] == "back"] == ["no"]:
            faults.append("braid")

    # the clothes
    spread = [clothes(v) for v in views]
    if not any(g is None for g in spread):
        far, a, b = max((apart(spread[a], spread[b]), a, b) for a, b in ((0, 1), (0, 2), (1, 2)))
        log["colours"] = [round(far, 1), a, b]
        if far >= FAR:
            pair("outfit", (a, b), lambda v: part(v, .15, .72))
    shod = {f["feet"] for f in figs}
    if "footwear" in shod and shod & {"bare", "animal"}:
        close = [eye.look("feet", FEET, fit(part(v, .78, 1))) for v in views]
        if {"bare", "footwear"} <= {f["feet"] for f in close if f}:
            faults.append("feet")

    # the whole sheet
    w = eye.look("whole", WHOLE, small(im, 1344))
    if w and w["figures"] == "more":
        faults.append("extra figure")
    if w and w["lettering"] == "yes":
        near = [eye.look("letters", LETTERS, fit(part(v, a, b), 1200)) for v in views for a, b in ((0, .55), (.45, 1))]
        if any(n and n["writing"] == "yes" for n in near):
            faults.append("lettering")

    # what was asked for
    if wants.get("sex"):
        other = {"man": "woman", "woman": "man"}[wants["sex"]]
        # Only when every view agrees: from one side alone a broad old woman is easily taken for a man.
        if any(figs[i]["sex"] == other for i in faces):
            seen = [eye.look("sexes", SEX, fit(part(views[i], 0, .5))) for i in faces]
            if all(s and s["sex"] == other for s in seen):
                faults.append("wrong sex")
    if wants.get("ears"):
        seen = {e["ears"] for e in (eye.look("ears", EARS, fit(head(views[i], .17))) for i in faces) if e}
        other = {"pointed": "round", "round": "pointed"}[wants["ears"]]
        if other in seen and wants["ears"] not in seen:
            faults.append("wrong ears")
    if wants.get("ranged"):
        seen = [r["weapon"] for r in (eye.look("ranged", RANGED, small(v, 896)) for v in views) if r]
        right = seen.count(wants["ranged"])
        if seen and (not right or right <= sum(w not in ("none", wants["ranged"]) for w in seen)):
            faults.append("wrong weapon")
    return list(dict.fromkeys(faults))


if __name__ == "__main__":
    print(json.dumps({"faults": check(Image.open(sys.argv[1]), json.loads(sys.argv[2]))}))
