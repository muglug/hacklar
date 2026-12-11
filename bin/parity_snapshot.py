"""Build an auditable PHP API snapshot from the pinned framework checkout."""
import hashlib
import json
import re
from pathlib import Path
import subprocess

from parity_source import parse


def blob_sha(source):
    data = source.encode()
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()


DECLARATION = re.compile(r"^\s*(?:(?:abstract|final|readonly)\s+)*(class|interface|trait|enum)\s+([A-Za-z_]\w*)", re.M)


def declared_names(source):
    """Top-level declarations by name; a light scan, since the inventory
    only lists what exists and the full parse covers mapped classes."""
    namespace = re.search(r"^namespace\s+([\w\\]+)\s*;", source, re.M)
    prefix = namespace.group(1) + "\\" if namespace else ""
    return [(prefix + name, kind) for kind, name in DECLARATION.findall(source)]


def build(root, manifest, source_index=None):
    root = Path(root)
    revision = manifest["revision"]
    if source_index:
        index = json.loads(Path(source_index).read_text())
        if index["revision"] != revision:
            raise ValueError("The upstream source index must match the pinned revision")
        expected = index["files"]
    else:
        head = subprocess.check_output(["git", "-C", root, "rev-parse", "HEAD"], text=True).strip()
        if head != revision:
            raise ValueError(f"Upstream HEAD is {head}; expected {revision}")
        expected = None
    pending = {entry["php"] for entry in manifest["classes"].values()}
    pending.update("src/" + name.replace("\\", "/") + ".php"
                   for targets in manifest.get("php_forwarding", {}).values() for name in targets)
    symbols, files, missing = {}, {}, set()
    while pending:
        path = min(pending)
        pending.remove(path)
        if path in files or path in missing:
            continue
        if not (root / path).is_file():
            missing.add(path)
            continue
        source = (root / path).read_text()
        sha = blob_sha(source)
        if expected is not None and expected.get(path) != sha:
            raise ValueError(f"{path}: source does not match the pinned Git blob")
        declarations = parse(source, path, "php")
        if not declarations:
            raise ValueError(f"{path}: no PHP declaration found")
        files[path] = {"git_blob": sha, "sha256": hashlib.sha256(source.encode()).hexdigest()}
        symbols.update(declarations)
        for node in declarations.values():
            for dependency in node["parents"] + node["interfaces"] + node["traits"]:
                if dependency.startswith("Illuminate\\"):
                    pending.add(manifest.get("php_dependency_paths", {}).get(dependency,
                        "src/" + dependency.replace("\\", "/") + ".php"))
    for node in symbols.values():
        for dependency in node["parents"] + node["interfaces"] + node["traits"]:
            if dependency.startswith("Illuminate\\") and dependency not in symbols:
                missing.add(manifest.get("php_dependency_paths", {}).get(dependency,
                    "src/" + dependency.replace("\\", "/") + ".php"))
    # Every upstream declaration under src/Illuminate, mapped or not, so the
    # checker can account for upstream classes that have no Hack port.
    inventory = {}
    if expected is None:
        for file in sorted((root / "src/Illuminate").rglob("*.php")):
            rel = str(file.relative_to(root))
            for name, kind in declared_names(file.read_text()):
                inventory[name] = {"kind": kind, "path": rel, "git_blob": blob_sha(file.read_text())}
    else:
        inventory = index.get("inventory", {})
    if expected is None:
        tests = sorted(str(file.relative_to(root / "tests")) for file in (root / "tests").rglob("*Test.php"))
    else:
        tests = index.get("test_inventory", [])
    return {"format": 1, "repository": manifest["repository"], "revision": revision,
            "test_inventory": tests,
            "files": dict(sorted(files.items())), "symbols": dict(sorted(symbols.items())),
            "inventory": dict(sorted(inventory.items())),
            "missing_sources": sorted(missing)}
