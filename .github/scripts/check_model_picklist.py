#!/usr/bin/env python3
"""Check that every restatement of the model picklist agrees (REUSE-2).

The list lived in five places and had already drifted: the options schema
listed six models, but the built-in fallback crushrc registered five, so
selecting the sixth in the Options tab pointed a slot at a model the fallback
never declared. The copies are:

  1-3. charm-crush/config.yaml `crush_{large,small,deep}_model` list(...)
  4.   the options' own defaults (`crush_*_model: "..."`), each must be listed
  5.   the third-party warning's `"$TPID"/...` alternation in run.sh
  6.   the fallback crushrc's `model add <id>` lines (superset: the local,
     conditional vision model is not part of the picklist)

The single source is .github/model-picklist.txt. Run from the repo root (CI
does) or anywhere: paths are resolved from this file's location.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PICKLIST = os.path.join(ROOT, ".github", "model-picklist.txt")
CONFIG = os.path.join(ROOT, "charm-crush", "config.yaml")
RUNSH = os.path.join(ROOT, "charm-crush", "rootfs", "run.sh")

SLOTS = ("large", "small", "deep")


def read_picklist():
    with open(PICKLIST, encoding="utf-8") as fh:
        ids = [line.strip() for line in fh
               if line.strip() and not line.lstrip().startswith("#")]
    if not ids:
        sys.exit("%s lists no models" % PICKLIST)
    return ids


def main():
    ids = read_picklist()
    errors = []

    config_lines = open(CONFIG, encoding="utf-8").read().splitlines()
    runsh = open(RUNSH, encoding="utf-8").read()

    found = {}
    for line in config_lines:
        m = re.match(r"^  crush_(large|small|deep)_model: list\(([^)]*)\)$", line)
        if m:
            found[m.group(1)] = [v.strip() for v in m.group(2).split("|")]
    for slot in SLOTS:
        got = found.get(slot)
        if got is None:
            errors.append("config.yaml has no crush_%s_model list(...) schema line" % slot)
        elif got != ids:
            errors.append("crush_%s_model list is %r, expected %r" % (slot, got, ids))

    for slot in SLOTS:
        m = re.search(r'^  crush_%s_model: "([^"]*)"' % slot, "\n".join(config_lines), re.M)
        if not m:
            errors.append("config.yaml has no crush_%s_model default" % slot)
        elif m.group(1) not in ids:
            errors.append("crush_%s_model default %r is not in the picklist"
                          % (slot, m.group(1)))

    # The third-party warning reads:
    #   "$TPID"/id1|"$TPID"/id2|...|ollama-local/*)
    alt_line = None
    for line in runsh.splitlines():
        if '"$TPID"/' in line and line.rstrip().endswith("|ollama-local/*)"):
            alt_line = line.strip()
            break
    if alt_line is None:
        errors.append("run.sh has no third-party model warning alternation")
    else:
        body = alt_line.split('"$TPID"/', 1)[1]
        body = body[: body.rindex("|ollama-local/*)")]
        got = ["ollama-cloud/" + v for v in body.split('|"$TPID"/')]
        if got != ids:
            errors.append("run.sh third-party warning lists %r, expected %r" % (got, ids))

    for mid in ids:
        if not re.search(r"^model add %s(?: |$)" % re.escape(mid), runsh, re.M):
            errors.append("run.sh fallback crushrc does not register %s" % mid)

    if errors:
        for err in errors:
            print("::error::" + err)
        print("model picklist check FAILED (source: %s)" % os.path.relpath(PICKLIST, ROOT))
        return 1
    print("model picklist OK (%d models in %d places)" % (len(ids), 6))
    return 0


if __name__ == "__main__":
    sys.exit(main())
