#!/usr/bin/env python3
"""Generate README.md from charm-crush/DOCS.md (single source of truth).

The repository shipped the same 300-line document twice: README.md for the
GitHub front page and charm-crush/DOCS.md for the add-on's Documentation tab.
They differed only in the logo path, and every prose edit had to be made twice
by hand.

charm-crush/DOCS.md is the source. README.md is generated from it with the
add-on-relative paths (`logo.png`, `../LICENSE`) rewritten to their
repo-relative forms. Run with `--check` in CI: it exits nonzero when README.md
is stale. Run with `--write` after editing DOCS.md.

Usage: sync_docs.py [--check|--write]
"""

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOCS = os.path.join(ROOT, "charm-crush", "DOCS.md")
README = os.path.join(ROOT, "README.md")
ADDON_LOGO = 'src="logo.png"'
REPO_LOGO = 'src="charm-crush/logo.png"'
ADDON_LICENSE = '](../LICENSE)'
REPO_LICENSE = '](LICENSE)'


def render(docs):
    if ADDON_LOGO not in docs:
        raise ValueError('DOCS.md no longer contains %s - update sync_docs.py' % ADDON_LOGO)
    return (docs.replace(ADDON_LOGO, REPO_LOGO, 1)
                .replace(ADDON_LICENSE, REPO_LICENSE, 1))


def main(argv):
    mode = argv[1] if len(argv) > 1 else "--check"
    if mode not in ("--check", "--write"):
        sys.exit("usage: sync_docs.py [--check|--write]")
    try:
        docs = open(DOCS, encoding="utf-8").read()
        expected = render(docs)
    except (OSError, ValueError) as exc:
        sys.exit(str(exc))
    try:
        actual = open(README, encoding="utf-8").read()
    except OSError as exc:
        sys.exit(str(exc))
    if mode == "--write":
        if actual != expected:
            open(README, "w", encoding="utf-8").write(expected)
            print("README.md regenerated from charm-crush/DOCS.md")
        else:
            print("README.md already in sync")
        return
    if actual != expected:
        sys.exit("README.md is stale: it must be charm-crush/DOCS.md with "
                 'src="logo.png" and ../LICENSE rewritten to the repo-relative '
                 "paths; run python3 .github/scripts/sync_docs.py --write")
    print("README.md matches charm-crush/DOCS.md")


if __name__ == "__main__":
    main(sys.argv)
