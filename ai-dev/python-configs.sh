#!/usr/bin/env bash

set -eu # Errors/undefined vars are fatal
set -o pipefail # Check all commands in a pipeline

# ai-dev's pyright project for its scip-python index (see
# ../mozsearch-shared/build-scip.sh) and its pull requests' (see
# ../mozsearch-shared/analyze-try.sh, and mozsearch's
# scripts/try-analyze-python.sh), as CHECKOUT/__searchfox_pyright.json (paths
# relative to CHECKOUT): ai-dev is a uv workspace (its pyproject.toml's
# [tool.uv.workspace]) of packages in agents/, libs/, services/ and tools/,
# each importing its own modules from its own directory (three services have
# a top-level `app` package, and several members `tests`), and the shared
# libraries (libs/*, ex: `bugzilla_client` from libs/bugzilla-client), as
# installed packages.  So each member is an execution environment rooted at
# its directory (its own modules first), with the libraries' directories as
# extraPaths, and the repository's root (bugbug, its scripts and tests) the
# last one; pyright's defaults would resolve none of the absolute imports of a
# member's own modules or of the libraries.
#
# Usage: python-configs.sh CHECKOUT

python3 -I - "$1" <<'PY'
import json, os, sys
root = sys.argv[1]
members = []
for group in ("agents", "libs", "services", "tools"):
    base = os.path.join(root, group)
    if not os.path.isdir(base):
        continue
    for name in sorted(os.listdir(base)):
        if os.path.isfile(os.path.join(base, name, "pyproject.toml")):
            members.append(f"{group}/{name}")
libs = [m for m in members if m.startswith("libs/")]
environments = [{"root": m, "extraPaths": [lib for lib in libs if lib != m]} for m in members]
environments.append({"root": ".", "extraPaths": libs})
config = {
    "exclude": ["**/node_modules", "**/.venv", "**/__pycache__"],
    "executionEnvironments": environments,
}
with open(os.path.join(root, "__searchfox_pyright.json"), "w") as f:
    json.dump(config, f, indent=2)
PY
