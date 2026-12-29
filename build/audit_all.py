"""Every read-only validator, run together, against a recorded baseline.

WHY A BASELINE AND NOT "ZERO FINDINGS". Some of these numbers cannot go to zero
and should not: `audit_label_windows` has two open findings that are genuine
disagreements about when Gondwana and Kazakhstania become identifiable, and
pretending otherwise would mean either falsifying a window or deleting a check.
What matters is that none of them moves BACKWARDS. So each check records what it
scored when it was adopted, and this fails when a number gets worse -- which is
the discipline the no-regression protocol asks for, applied to the audits
themselves rather than only to the frame switch.

  Deep Research/research reports/NO-REGRESSION-PROTOCOL.md section 5 is the
  source of these baselines. If a number legitimately improves, tighten the
  baseline here in the same commit, so the ratchet only ever turns one way.

    python3 audit_all.py            # all of them
    python3 audit_all.py --quick    # skip the two that need pyGPlates (~2 min)

Read-only throughout: nothing here writes to build/ or web/.
"""
import io
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MODELING = os.path.join(ROOT, "Deep Research", "modeling")
PY = sys.executable


class Check:
    """One validator, with what it must not do worse than."""

    def __init__(self, name, script, pattern, worse, baseline, why, slow=False):
        self.name, self.script, self.pattern = name, script, pattern
        self.worse, self.baseline, self.why, self.slow = worse, baseline, why, slow


def _n(txt, pattern):
    m = re.search(pattern, txt, re.M)
    return int(m.group(1)) if m else None


CHECKS = [
    Check("cards · HIGH", os.path.join(MODELING, "audit_cards.py"),
          r"=+ HIGH \((\d+)\)", "gt", 0,
          "a factual error in user-visible card text"),
    Check("cards · MED", os.path.join(MODELING, "audit_cards.py"),
          r"=+ MED \((\d+)\)", "gt", 0,
          "an unhedged contested claim, a date drift, or a coverage gap"),
    Check("label windows", os.path.join(MODELING, "audit_label_windows.py"),
          r"matched to a known block or assembly; (\d+) findings", "gt", 2,
          "a label drawn when the entity it names did not exist"),
    Check("curated biota · exceptions", os.path.join(MODELING, "audit_curated_biota.py"),
          r"EXCEPTION (\d+)", "ne", 12,
          "the twelve localities the province model must never overwrite. A run that "
          "reclassifies Solnhofen as province-typical is a bug. (Ten until 2026-09, "
          "when Wallacea joined them: its whole meaning is what did NOT cross "
          "Wallace's Line, and the crust code it shares with Sundaland would "
          "otherwise put tigers and orangutans on it. Twelve from 2026-09-22, with "
          "the Arctic Azolla Bloom: an ocean freshened enough to grow a fern.)"),
    Check("curated biota · conflicts", os.path.join(MODELING, "audit_curated_biota.py"),
          r"CONFLICT (\d+)", "gt", 0,
          "a curated entry whose exception flag disagrees with what it looks like"),
    Check("climate table", os.path.join(MODELING, "climate_audit.py"),
          r"^(\d+) findings", "gt", 1,
          "the GMST/CO2/O2 table against PhanDA and Krause. One INFO finding is "
          "the faint-young-Sun check PASSING and is expected"),
    Check("ice extent", os.path.join(HERE, "ice_audit.py"),
          r"^(\d+) of \d+ checked keyframes fall outside", "gt", 1,
          "drawn ice area against the literature range, per keyframe. The one "
          "allowed finding is 570 Ma, and it is a KNOWN LIMIT of choosing one "
          "reference frame, not a defect: see README section 9"),
    Check("label duplicates", os.path.join(HERE, "audit_label_dupes.py"),
          r"overlapping windows\): (\d+) of", "gt", 0,
          "two labels for one feature at one moment. features.py grows by "
          "accretion, and a feature re-added as the kind it really is leaves "
          "the older entry shipping too -- which put a sea-typed Lake Pannon "
          "in the western Mediterranean, 1,500 km from its own basin"),
    Check("label plate vs text", os.path.join(HERE, "audit_label_plate.py"),
          r"^(\d+) findings", "gt", 0,
          "a label whose coordinate is a PALAEO position that happens to be land "
          "today, so it is silently tracked on whichever continent now sits "
          "there. Found eleven, including all four Sloss seas"),
    Check("placeholder ground", os.path.join(HERE, "audit_ground.py"),
          r"(\d+) keyframes with placeholder ground", "gt", 0,
          "a coast, shelf or plain the source left blank, back again because an "
          "elevation was rebuilt and ground.py was not run after it"),
    Check("label home", os.path.join(HERE, "audit_label_home.py"),
          r"tracked names, (\d+) findings", "gt", 0,
          "a name standing on ground that is not its own: carried back to the "
          "present on the plate under it, the drawn position is not where the "
          "feature is. The Navajo Erg stood in the Pacific at 199 Ma and every "
          "other label audit passed it"),
    Check("province markers describable", os.path.join(HERE, "provinces.py"),
          r"province markers undescribable: (\d+)", "gt", 0,
          "every taxon the province model can name must have an icon, a rank and "
          "a sentence, or the card shows fewer organisms than the province has. "
          "This selftest existed and was correct and was never wired to the gate"),
    # --- THE BIOTA CARDS (2026-09). audit_biota.py replays every card the app can
    # show, from the SHIPPED life.json, against the taxon registry. The first
    # eleven are zero and stay zero: each is a class of error a reader reported
    # (an animal at an age it did not live, on crust it never reached, under a
    # drawing of something else; a land card with plants and no animals), and the
    # registry + composer make each one impossible to author rather than merely
    # unlikely. The last is a ratchet: a "parent-form drawing" is a DECLARED
    # approximation -- a brontothere drawn as a rhino -- and may only go down.
    Check("biota · registry invalid", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA registry invalid entries: (\d+)", "gt", 0,
          "a registry entry that breaks the schema in build/taxa/SCHEMA.md"),
    Check("biota · unregistered names", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA unregistered names on cards: (\d+)", "gt", 0,
          "an organism on a card that the registry does not know, so nothing "
          "vouches for its age, its place or its drawing"),
    Check("biota · no drawing", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA taxa with no drawing: (\d+)", "gt", 0,
          "a taxon whose form resolves to no icon; there is no realm fallback"),
    Check("biota · wrong form", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA form findings: (\d+)", "gt", 0,
          "the classification contradicts the body form, so the drawing is of "
          "something else -- how Ursus came to be a coyote"),
    Check("biota · anachronisms", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA anachronisms: (\d+)", "gt", 0,
          "a taxon on a card at an age it was not alive (Bison at 60 Ma)"),
    Check("biota · misplaced", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA misplaced taxa: (\d+)", "gt", 0,
          "a taxon on a card whose crust it never lived on (moose in Patagonia)"),
    Check("biota · outside own range", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA taxa outside their own range within a region: (\d+)", "gt", 0,
          "a narrow endemic shown across the whole continent-sized region that "
          "contains it (alligators on the Great Lakes, edelweiss on the Urals)"),
    Check("biota · land cards on drowned ground", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA land cards on drowned ground: (\d+)", "gt", 0,
          "a present-day label the DEM puts under deep water whose card lists land "
          "life (ants and crocodiles on the Shatsky Rise): add it to biota.SUBMERGED"),
    Check("biota · curated conflicts", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA curated-vs-range conflicts: (\d+)", "gt", 0,
          "a curated list claims a taxon for a label its registry range excludes; "
          "one of the two is wrong and someone has to decide which"),
    Check("biota · land cards, no fauna", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA land card-ages with no fauna: (\d+)", "gt", 0,
          "a land card after 385 Ma that shows plants and no animals"),
    Check("biota · land cards, no flora", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA land card-ages with no flora: (\d+)", "gt", 0,
          "a land card after 385 Ma that shows animals and no plants"),
    Check("biota · thin cards", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA thin card-ages \(under 4 organisms\): (\d+)", "gt", 0,
          "a card with fewer than four organisms on it"),
    Check("biota · no biota at all", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA card-ages with NO biota at all: (\d+)", "gt", 0,
          "a label that should carry a biota panel and carries none at some age"),
    Check("biota · homeless labels", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA homeless labels: (\d+)", "gt", 0,
          "a card label with no home crust (add it to biota.LABEL_HOME): nothing "
          "local can be placed on it"),
    Check("biota · parent-form drawings", os.path.join(HERE, "audit_biota.py"),
          r"^BIOTA drawn from a PARENT form \(declared approximation\): (\d+)", "gt", 0,
          "taxa drawn with a parent form's icon because their own form has "
          "nothing to trace. Declared, counted, and only allowed to fall: 33 at "
          "the start, 0 since 2026-09-22, when the last seventeen forms were "
          "drawn by hand (fix_form_icons.HAND)"),
    Check("frame gate · true regressions", os.path.join(MODELING, "regression_gate.py"),
          r"^  TRUE\s+(\d+)", "gt", 0,
          "features the frame switch made worse with no other explanation",
          slow=True),
]


def run_one(script, cwd):
    try:
        p = subprocess.run([PY, script], cwd=cwd, capture_output=True, text=True,
                           timeout=3600)
    except Exception as e:                                 # noqa: BLE001
        return f"FAILED TO RUN: {e}"
    return (p.stdout or "") + (p.stderr or "")


def main():
    quick = "--quick" in sys.argv
    outs, rows, bad = {}, [], 0
    for c in CHECKS:
        if quick and c.slow:
            rows.append((c.name, None, c.baseline, "skipped"))
            continue
        if c.script not in outs:
            cwd = MODELING if c.script.startswith(MODELING) else HERE
            print(f"  running {os.path.basename(c.script)} ...", flush=True)
            outs[c.script] = run_one(c.script, cwd)
        got = _n(outs[c.script], c.pattern)
        if got is None:
            # A check that cannot read its own script's output is a broken check,
            # and a broken check silently passing is the failure mode this whole
            # file exists to prevent (see README section 7.10).
            rows.append((c.name, None, c.baseline, "UNREADABLE"))
            bad += 1
            continue
        worse = (got > c.baseline) if c.worse == "gt" else (got != c.baseline)
        rows.append((c.name, got, c.baseline, "WORSE" if worse else "ok"))
        bad += bool(worse)

    w = max(len(r[0]) for r in rows)
    print()
    print(f"  {'check'.ljust(w)}   now   baseline   verdict")
    for name, got, base, verdict in rows:
        g = "  -" if got is None else f"{got:>3}"
        print(f"  {name.ljust(w)}   {g}   {base:>8}   {verdict}")
    print()
    if bad:
        print(f"{bad} check(s) moved backwards. Each one means:")
        for c in CHECKS:
            for name, _g, _b, v in rows:
                if name == c.name and v != "ok" and v != "skipped":
                    print(f"  - {c.name}: {c.why}")
        print("\nFix it, or move the baseline in audit_all.py IN THE SAME COMMIT "
              "and say why.")
        return 1
    print("all validators at or better than baseline")
    return 0


if __name__ == "__main__":
    sys.exit(main())
