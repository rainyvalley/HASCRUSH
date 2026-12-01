#!/usr/bin/env python3
"""Resolve the base image for one architecture from charm-crush/build.yaml.

The workflow used to cut the value out with a sed range (`/^build_from:/,
/^labels:/`) and silently fall back to a hard-coded image when the arch entry
was missing, so a malformed build.yaml built something the file did not say.
This reads the YAML and fails the job instead.

Usage: build_from.py BUILD.yaml ARCH   -> prints `from=<image>` (GITHUB_OUTPUT)
"""

import re
import sys

import yaml

# A base image reference is passed to `docker buildx build --build-arg`; keep
# it to characters that can appear in an image name so a crafted build.yaml
# cannot smuggle in shell syntax through $GITHUB_OUTPUT.
SAFE_IMAGE = re.compile(r"[A-Za-z0-9._/:@+-]+")


def main(argv):
    if len(argv) != 3:
        sys.exit("usage: build_from.py BUILD.yaml ARCH")
    path, arch = argv[1], argv[2]
    try:
        with open(path, encoding="utf-8") as fh:
            doc = yaml.safe_load(fh)
    except OSError as exc:
        sys.exit("cannot read %s: %s" % (path, exc))
    except yaml.YAMLError as exc:
        sys.exit("%s is not valid YAML: %s" % (path, exc))
    build_from = doc.get("build_from") if isinstance(doc, dict) else None
    if not isinstance(build_from, dict):
        sys.exit("%s has no build_from map" % path)
    image = build_from.get(arch)
    if not isinstance(image, str) or not image.strip():
        sys.exit("%s has no build_from.%s entry" % (path, arch))
    image = image.strip()
    if not SAFE_IMAGE.fullmatch(image):
        sys.exit("build_from.%s has characters that are not valid in an image reference: %r"
                 % (arch, image))
    print("from=%s" % image)


if __name__ == "__main__":
    main(sys.argv)
