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

Every `model add` registration the fallback writes must also carry
--default-max-tokens, local/custom ids included: a slot selected by id gets no
flags from apply_model_slot, and no output limit breaks session title
generation ("max_tokens must be positive, got: 0").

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
        pattern = re.compile(r"^model add %s(?: |$)" % re.escape(mid), re.M)
        m = pattern.search(runsh)
        if not m:
            errors.append("run.sh fallback crushrc does not register %s" % mid)
            continue
        line = runsh[m.start():].splitlines()[0]
        # crush selects a slot by id only (apply_model_slot rewrites the id and
        # adds no flags), so a registration without --default-max-tokens leaves
        # the slot with no output limit and breaks session title generation
        # ("max_tokens must be positive, got: 0").
        if not re.search(r"--default-max-tokens\s+[1-9][0-9]*", line):
            errors.append("run.sh registers %s without --default-max-tokens" % mid)

    # Every fixed registration needs the same output limit, including the
    # local/custom ids that are deliberately NOT in the picklist (the LAN
    # vision model, and whatever a user points a *_custom field at). The loop
    # above only walks picklist ids, so local ids used to escape this check.
    for m in re.finditer(r"^model add (\S+).*$", runsh, re.M):
        mid = m.group(1)
        if mid in ids:
            continue
        if not re.search(r"--default-max-tokens\s+[1-9][0-9]*", m.group(0)):
            errors.append("run.sh registers %s without --default-max-tokens" % mid)

    if errors:
        for err in errors:
            print("::error::" + err)
        print("model picklist check FAILED (source: %s)" % os.path.relpath(PICKLIST, ROOT))
        return 1
    print("model picklist OK (%d models in %d places)" % (len(ids), 6))
    return 0


if __name__ == "__main__":
    sys.exit(main())
