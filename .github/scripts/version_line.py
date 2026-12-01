#!/usr/bin/env python3
"""One grammar for charm-crush/config.yaml's `version:` line.

The changelog gate and bump_version.py used to disagree: bump_version.py only
matched a double-quoted `version: "1.2.3"` while check_changelog.sh accepted
the value with or without quotes. A config that was valid for one script was
invisible to the other, so a bump could slip past the gate.

Both now use this module. The version is three dot-separated numbers and may
be double-quoted, single-quoted or bare; anything else is not a version line.

CLI: version_line.py CONFIG.yaml  -> prints the version, exits nonzero if the
file has no version line.
"""

import re
import sys

VERSION_RE = re.compile(
    r'^version:[ \t]*(?:"(?P<dq>\d+\.\d+\.\d+)"'
    r"|'(?P<sq>\d+\.\d+\.\d+)'"
    r"|(?P<bare>\d+\.\d+\.\d+))[ \t]*$",
    re.M,
)


def find_version(text):
    """Return the regex match for the version line, or None."""
    return VERSION_RE.search(text)


def get_version(text):
    """Return the version string, or None."""
    m = find_version(text)
    if m is None:
        return None
    return m.group("dq") or m.group("sq") or m.group("bare")


def main(argv):
    if len(argv) != 2:
        sys.exit("usage: version_line.py CONFIG.yaml")
    try:
        text = open(argv[1], encoding="utf-8").read()
    except OSError as exc:
        sys.exit("cannot read %s: %s" % (argv[1], exc))
    version = get_version(text)
    if version is None:
        sys.exit("%s has no version line" % argv[1])
    print(version)


if __name__ == "__main__":
    main(sys.argv)
