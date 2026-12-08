"""Structural findings are review work, not a claim of behavioral compatibility."""
import hashlib
import json
import re

from parity_source import tokenize, compact


NATIVE_PHP = {"ArrayAccess", "Closure", "Countable", "DateTime", "DateTimeImmutable",
              "Exception", "Iterator", "IteratorAggregate", "JsonSerializable",
              "RuntimeException", "Serializable", "SessionHandlerInterface", "Stringable",
              "Throwable", "Traversable"}


def normalize_type(value):
    value = (value or "").strip().lstrip("\\")
    if value.startswith("Awaitable<") and value.endswith(">"):
        value = value[10:-1]
    if value.startswith("?"):
        return "|".join(sorted({"null", normalize_type(value[1:])}))
    depth, start, parts = 0, 0, []
    for index, character in enumerate(value):
        if character in "<([{":
            depth += 1
        elif character in ">)]}":
            depth -= 1
        elif character == "|" and depth == 0:
            parts.append(value[start:index])
            start = index + 1
    if parts:
        parts.append(value[start:])
        return "|".join(sorted(set(normalize_type(p) for p in parts)))
    value = value.replace("$this", "this")
    if value in {"static", "self"}:
        return "this"
    if value in {"integer", "boolean", "double"}:
        return {"integer": "int", "boolean": "bool", "double": "float"}[value]
    if value in {"Closure", "callable"} or value.startswith(("(function(", "function(", "callable(")):
        return "callable"
    if value == "array" or value.startswith(("array<", "array{", "vec<", "dict<", "keyset<", "shape(", "tuple(")) or value.endswith("[]"):
        return "array"
    return value.replace(" ", "")


def normalize_default(value):
    if value in {"vec[]", "dict[]", "keyset[]", "array()", "shape()"}:
        return "[]"
    # Hack spells PHP's array literals vec[...]/dict[...] and may root a
    # global constant with a backslash; both are the same default.
    if value and re.fullmatch(r"(vec|dict|keyset)\[.*\]", value, re.S):
        return value[value.index("["):]
    if value and re.fullmatch(r"\\[A-Za-z_\\]*(::)?[A-Z_][A-Z0-9_]*", value):
        return value[1:]
    if value and re.fullmatch(r"-?\d+\.0", value):
        return value[:-2]
    if value and len(value) > 1 and value[0] in "'\"" and value[-1] == value[0] and "\\" not in value:
        return json.dumps(value[1:-1])
    return value


def normalize_signature(value):
    tokens = [token for token in tokenize(value) if token.kind != "doc"]
    return compact(token for index, token in enumerate(tokens)
                   if not (token.text == "," and index + 1 < len(tokens)
                           and tokens[index + 1].text in {")", "]", "}", ">"}))


def finding(kind, name, method, expected, actual):
    return {"id": f"{kind}:{name}::{method}", "kind": kind, "class": name,
            "method": method, "expected": expected, "actual": actual}


def compare(name, php, hack, canonical_hack=lambda value: value):
    findings = []
    for method, expected in sorted(php.items()):
        if expected["visibility"] == "private":
            continue
        actual = hack.get(method)
        if actual is None or actual["visibility"] == "private":
            findings.append(finding("missing_method", name, method,
                {"signature": normalize_signature(expected["signature"]), "visibility": expected["visibility"],
                 "origin": expected["origin"]}, None))
            continue
        for field in ["visibility", "static", "required", "variadic"]:
            if expected[field] != actual[field]:
                findings.append(finding(field, name, method, expected[field], actual[field]))
        ep, ap = expected["parameters"], actual["parameters"]
        if len(ep) != len(ap):
            findings.append(finding("parameter_count", name, method, len(ep), len(ap)))
        for field in ["name", "default", "by_reference"]:
            length = min(len(ep), len(ap))
            e = [normalize_default(p[field]) if field == "default" else p[field] for p in ep[:length]]
            a = [normalize_default(canonical_hack(p[field])) if field == "default" else p[field] for p in ap[:length]]
            if e != a:
                findings.append(finding("parameter_" + field, name, method, e, a))
        for index, (e, a) in enumerate(zip(ep, ap)):
            # An omitted PHP type is not evidence that a narrower Hack type is valid.
            # Preserve it in the signatures; explicit and documented types are checked.
            et = normalize_type(e.get("type") or e.get("doc_type"))
            at = normalize_type(canonical_hack(a.get("type")))
            if et and et != at:
                findings.append(finding(f"parameter_type_{index}", name, method, et, at))
        et = normalize_type(expected.get("return_type") or expected.get("doc_return"))
        at = normalize_type(canonical_hack(actual.get("return_type")))
        if et and et != at:
            findings.append(finding("return_type", name, method, et, at))
    for method, actual in sorted(hack.items()):
        if method not in php and actual["visibility"] != "private":
            findings.append(finding("unexpected_method", name, method, None,
                {"signature": normalize_signature(canonical_hack(actual["signature"])),
                 "visibility": actual["visibility"], "origin": canonical_hack(actual["origin"])}))
    return findings


def compare_enum(name, php, hack, canonical_hack=lambda value: value):
    findings = []
    if php["backing_type"] != hack["backing_type"]:
        findings.append(finding("enum_backing_type", name, "<enum>", php["backing_type"], hack["backing_type"]))
    expected, actual = php["cases"], hack["cases"]
    for case, value in sorted(expected.items()):
        if case not in actual:
            findings.append(finding("enum_missing_case", name, case, value, None))
        elif normalize_default(value) != normalize_default(canonical_hack(actual[case])):
            findings.append(finding("enum_case_value", name, case, value, canonical_hack(actual[case])))
    for case in sorted(actual.keys() - expected.keys()):
        findings.append(finding("enum_unexpected_case", name, case, None, canonical_hack(actual[case])))
    return findings


def fingerprints(findings):
    return {item["id"]: hashlib.sha256(json.dumps(item, sort_keys=True).encode()).hexdigest()
            for item in findings}
