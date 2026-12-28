"""User Vue preset: prefer machine-local / Nix TypeScript SDK over legacy project-local versions.

Loads the bundled rassumfrassum `vue` preset, prioritizing:
1. `VUE_LOCAL_TSDK` (set declaratively by Nix Home Manager to `pkgs.typescript_5`)
2. `tsc` found in PATH (resolving Nix/global TypeScript 5.x lib directory)
3. `~/.local/node_modules/typescript/lib` (manual fallback)
4. Bundled `_find_tsdk()` (project-local node_modules/typescript/lib)
"""

import os
import shutil
from functools import cache
from pathlib import Path

from rassumfrassum.presets import vue as _base_vue

_orig_find_tsdk = _base_vue._find_tsdk


@cache
def _prefer_local_tsdk() -> str | None:
    """Prefer Nix / machine-local TypeScript SDK, falling back to project-local."""
    candidates: list[Path] = []

    if env_tsdk := os.environ.get('VUE_LOCAL_TSDK'):
        candidates.append(Path(env_tsdk))

    if tsc := shutil.which('tsc'):
        for parent in Path(os.path.realpath(tsc)).parents:
            cand = parent / 'lib' / 'node_modules' / 'typescript' / 'lib'
            if (cand / 'typescript.js').exists():
                candidates.append(cand)
                break
            cand2 = parent / 'lib'
            if (cand2 / 'typescript.js').exists():
                candidates.append(cand2)
                break

    home = Path.home()
    candidates.extend([
        home / '.local' / 'node_modules' / 'typescript' / 'lib',
        home / '.local' / 'lib' / 'node_modules' / 'typescript' / 'lib',
    ])

    for cand in candidates:
        if (cand / 'typescript.js').exists():
            return str(cand)

    return _orig_find_tsdk()


_base_vue._find_tsdk = _prefer_local_tsdk


def servers():
    return _base_vue.servers()


def logic_class():
    return _base_vue.logic_class()
