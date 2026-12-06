"""Read declarations without treating method bodies or comments as declarations."""
from dataclasses import dataclass
import json
from pathlib import Path
import re
import subprocess


@dataclass
class Token:
    text: str
    start: int
    line: int
    kind: str = ""


PATTERN = re.compile(r'''(?P<space>\s+)|(?P<doc>/\*\*.*?\*/)|(?P<comment>/\*.*?\*/|//[^\n]*)|(?P<string>'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")|(?P<word>\$?[A-Za-z_\\][A-Za-z_0-9\\]*)|(?P<symbol>\.\.\.|::|=>|->|.)''', re.S)
TYPE_REFERENCE = re.compile(
    r'''(?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")|\\?[A-Za-z_][A-Za-z_0-9\\]*'''
)


def tokenize(source, language="hack"):
    if language == "php":
        script = Path(__file__).with_name("parity-tokenize.php")
        # PHP reports byte offsets, while Python indexes Unicode codepoints.
        raw = subprocess.check_output(["php", script], input=source.encode())
        encoded = source.encode()
        return [Token(text, len(encoded[:start].decode()), line, kind)
                for text, start, line, kind in json.loads(raw)]
    tokens = []
    line = 1
    for match in PATTERN.finditer(source):
        kind = match.lastgroup
        text = match.group()
        if kind not in {"space", "comment"}:
            tokens.append(Token(text, match.start(), line, kind))
        line += text.count("\n")
    return tokens


def matching(tokens, start, opening=None, closing=None):
    opening = opening or tokens[start].text
    closing = closing or {"(": ")", "[": "]", "{": "}", "<": ">", "#[": "]"}[opening]
    depth = 1
    for index in range(start + 1, len(tokens)):
        text = tokens[index].text
        if text == opening:
            depth += 1
        elif text == closing:
            depth -= 1
            if depth == 0:
                return index
    raise ValueError(f"Unterminated {opening} on line {tokens[start].line}")


def split(tokens, delimiter=","):
    result, start, index = [], 0, 0
    while index < len(tokens):
        text = tokens[index].text
        if text in {"(", "[", "{", "<", "#["}:
            index = matching(tokens, index)
        elif text == delimiter:
            result.append(tokens[start:index])
            start = index + 1
        index += 1
    if tokens[start:]:
        result.append(tokens[start:])
    return result


def compact(tokens):
    return "".join(t.text for t in tokens if t.kind != "doc")


def parameters(tokens):
    params = []
    for part in split(tokens):
        # Attributes can contain variables too; remove them before finding names.
        cleaned, index = [], 0
        while index < len(part):
            text = part[index].text
            if text == "#[":
                index = matching(part, index)
            elif text == "<" and index + 1 < len(part) and part[index + 1].text == "<":
                index += 2
                while index + 1 < len(part) and not (part[index].text == ">" and part[index + 1].text == ">"):
                    index += 1
                index += 1
            else:
                cleaned.append(part[index])
            index += 1
        variable = next((i for i, t in enumerate(cleaned) if re.fullmatch(r"\$\w+", t.text)), None)
        if variable is None:
            continue
        before, after = cleaned[:variable], cleaned[variable + 1:]
        reference = len(before) - 1 if before and before[-1].text == "&" else None
        default = next((i for i, t in enumerate(after) if t.text == "="), None)
        params.append({
            "name": cleaned[variable].text[1:],
            "type": compact([t for i, t in enumerate(before) if i != reference and t.text not in {"public", "protected", "private", "readonly", "inout", "..."}]),
            "optional": default is not None,
            "default": compact(after[default + 1:]) if default is not None else None,
            "variadic": any(t.text == "..." for t in before),
            "by_reference": reference is not None or any(t.text == "inout" for t in before),
        })
    return params


def resolve(name, namespace, aliases):
    if name.startswith("\\"):
        return name[1:]
    first, *tail = name.split("\\")
    if first in aliases:
        return "\\".join([aliases[first], *tail])
    return namespace + "\\" + name if namespace else name


def resolve_type(value, aliases):
    def replace(match):
        name = match.group()
        if name.startswith(("'", '"')):
            return name
        first, *tail = name.lstrip("\\").split("\\")
        alias = aliases.get(first)
        if alias is None or (name.startswith("\\") and alias != first):
            return name
        return "\\".join([alias, *tail])
    return TYPE_REFERENCE.sub(replace, value)


def import_aliases(parts):
    if not parts or parts[0].text in {"function", "const"}:
        return {}
    if parts[0].text in {"namespace", "type"}:
        parts = parts[1:]

    aliases = {}
    for imported in split(parts):
        group = next((i for i, token in enumerate(imported) if token.text == "{"), None)
        if group is None:
            prefix, entries = "", [imported]
        else:
            prefix = compact(imported[:group])
            entries = split(imported[group + 1:matching(imported, group)])
        for entry in entries:
            if entry[0].text in {"function", "const"}:
                continue
            name = (prefix + entry[0].text).lstrip("\\")
            alias = entry[-1].text if any(t.text == "as" for t in entry) else name.split("\\")[-1]
            aliases[alias] = name
    return aliases


def documented_methods(doc, origin, path, line):
    result = {}
    for match in re.finditer(r"@method\s+(?:(static)\s+)?([^\n]+?)\s+(\w+)\(", doc):
        static, return_type, name = match.groups()
        tail = tokenize(doc[match.end() - 1:])
        end = matching(tail, 0)
        params = parameters(tail[1:end])
        result[name] = {"origin": origin, "path": path, "line": line + doc[:match.start()].count("\n"),
            "visibility": "public", "static": bool(static), "parameters": params,
            "required": max((i + 1 for i, p in enumerate(params) if not p["optional"] and not p["variadic"]), default=0),
            "variadic": any(p["variadic"] for p in params), "return_type": "", "doc_return": return_type,
            "signature": match.group() + compact(tail[1:end]) + ")", "declaration_kind": "doc"}
    return result


def parse(source, path, language="hack"):
    tokens = tokenize(source, language)
    namespace, aliases, symbols, index = "", {}, {}, 0
    while index < len(tokens):
        text = tokens[index].text
        if text == "namespace":
            namespace = tokens[index + 1].text
            index += 2
        elif text == "use":
            end = next(i for i in range(index, len(tokens)) if tokens[i].text == ";")
            aliases.update(import_aliases(tokens[index + 1:end]))
            index = end
        elif text in {"class", "trait", "interface", "enum"} and (index == 0 or tokens[index - 1].text != "::"):
            name_index = index + 1
            if text == "enum" and language == "hack" and tokens[name_index].text == "class":
                name_index += 1
                text = "enum class"
            name = tokens[name_index].text
            if not re.fullmatch(r"[A-Za-z_]\w*", name):
                index += 1
                continue
            full = namespace + "\\" + name if namespace else name
            header_end = name_index + 1
            while tokens[header_end].text != "{":
                if tokens[header_end].text == "<":
                    header_end = matching(tokens, header_end)
                header_end += 1
            end = matching(tokens, header_end)
            node = {"kind": text, "path": path, "line": tokens[index].line,
                    "parents": [], "interfaces": [], "traits": [], "trait_aliases": [], "methods": {}}
            if text == "enum":
                backing_type = tokens[index + 3].text if tokens[index + 2].text == ":" else None
                node["enum"] = {"backing_type": backing_type, "cases": {}}
            docs = [t for t in tokens[:index] if t.kind == "doc"]
            if docs:
                doc = docs[-1]
                node["documented_methods"] = documented_methods(doc.text, full, path, doc.line)
                node["mixins"] = [resolve(m, namespace, aliases) for m in re.findall(r"@mixin\s+([\\\w]+)", doc.text)]
            mode, pos = None, name_index + 1
            while pos < header_end:
                current = tokens[pos].text
                if current == "<":
                    pos = matching(tokens, pos)
                elif current in {"extends", "implements"}:
                    mode = "interfaces" if current == "implements" or text == "interface" else "parents"
                elif mode and re.fullmatch(r"\\?[A-Za-z_][A-Za-z_0-9\\]*", current):
                    node[mode].append(resolve(current, namespace, aliases))
                pos += 1
            pos, boundary = header_end + 1, header_end + 1
            while pos < end:
                current = tokens[pos].text
                if text == "enum" and (current == "case" or (
                    language == "hack" and re.fullmatch(r"[A-Za-z_]\w*", current)
                    and tokens[pos + 1].text == "="
                )):
                    case_index = pos + 1 if current == "case" else pos
                    case_name = tokens[case_index].text
                    value_start = case_index + 1
                    stop = next((i for i in range(value_start, end) if tokens[i].text == ";"), None)
                    if stop is None:
                        raise ValueError(f"Unterminated enum case at {path}:{tokens[case_index].line}")
                    value = compact(tokens[value_start + 1:stop]) if tokens[value_start].text == "=" else None
                    node["enum"]["cases"][case_name] = value
                    pos, boundary = stop, stop + 1
                elif current == "use":
                    stop = next(i for i in range(pos + 1, end) if tokens[i].text in {";", "{"})
                    for used in split(tokens[pos + 1:stop]):
                        node["traits"].append(resolve(used[0].text, namespace, aliases))
                    if tokens[stop].text == "{":
                        alias_end = matching(tokens, stop)
                        for adaptation in split(tokens[stop + 1:alias_end], ";"):
                            raw = compact(adaptation)
                            match = re.fullmatch(r"(?:(.*?)::)?(\w+)as(?:(public|protected|private))?(\w+)?", raw)
                            if match:
                                origin, method, visibility, alias = match.groups()
                                node["trait_aliases"].append({"trait": resolve(origin, namespace, aliases) if origin else None,
                                    "method": method, "visibility": visibility, "alias": alias})
                            else:
                                node.setdefault("unresolved_trait_adaptations", []).append(raw)
                        pos = alias_end
                    else:
                        pos = stop
                    boundary = pos + 1
                elif current == "function" and pos + 1 < end and tokens[pos + 1].text != "(":
                    method_index = pos + (2 if tokens[pos + 1].text == "&" else 1)
                    method = tokens[method_index].text
                    param_start = method_index + 1
                    if tokens[param_start].text == "<":
                        param_start = matching(tokens, param_start) + 1
                    if tokens[param_start].text != "(":
                        raise ValueError(f"Invalid signature at {path}:{tokens[pos].line}")
                    param_end = matching(tokens, param_start)
                    params = parameters(tokens[param_start + 1:param_end])
                    tail_end = param_end + 1
                    while tail_end < end and tokens[tail_end].text not in {"{", ";"}:
                        if tokens[tail_end].text in {"(", "[", "<"}:
                            tail_end = matching(tokens, tail_end)
                        tail_end += 1
                    tail = tokens[param_end + 1:tail_end]
                    colon = next((i for i, t in enumerate(tail) if t.text == ":"), None)
                    prefix = tokens[boundary:pos]
                    words = {t.text for t in prefix if t.kind != "doc"}
                    docs = [t.text for t in prefix if t.kind == "doc"]
                    doc_return = re.search(r"@return\s+([^\n]+)", docs[-1]) if docs else None
                    doc_params = dict((name, typ.strip()) for typ, name in
                        re.findall(r"@param\s+([^\n]+?)\s+\$(\w+)", docs[-1])) if docs else {}
                    for param in params:
                        param["type"] = resolve_type(param["type"], aliases)
                        if param["name"] in doc_params:
                            param["doc_type"] = resolve_type(doc_params[param["name"]], aliases)
                    node["methods"][method] = {
                        "origin": full, "path": path, "line": tokens[pos].line,
                        "visibility": "private" if "private" in words else "protected" if "protected" in words else "public",
                        "static": "static" in words,
                        "parameters": params,
                        "required": max((i + 1 for i, p in enumerate(params) if not p["optional"] and not p["variadic"]), default=0),
                        "variadic": any(p["variadic"] for p in params),
                        "return_type": resolve_type(compact(tail[colon + 1:]), aliases) if colon is not None else "",
                        "doc_return": resolve_type(doc_return.group(1).rstrip(" */"), aliases) if doc_return else None,
                        "signature": source[tokens[pos].start:tokens[tail_end].start].strip(),
                    }
                    pos = matching(tokens, tail_end) if tokens[tail_end].text == "{" else tail_end
                    boundary = pos + 1
                elif current in {"{", "(", "["}:
                    pos = matching(tokens, pos)
                elif current == ";":
                    boundary = pos + 1
                pos += 1
            symbols[full] = node
            index = end
        index += 1
    return symbols


def effective_methods(name, symbols, forwarding=None, visiting=None):
    visiting = set(visiting or ())
    if name in visiting:
        return {}, [name]
    if name not in symbols:
        return {}, [name]
    visiting.add(name)
    node, methods, unresolved = symbols[name], {}, []
    for dependency in node["interfaces"] + node["parents"] + node["traits"]:
        inherited, missing = effective_methods(dependency, symbols, forwarding, visiting)
        methods.update({k: v for k, v in inherited.items() if v["visibility"] != "private"})
        unresolved.extend(missing)
    for alias in node.get("trait_aliases", []):
        source = methods.get(alias["method"])
        if alias["trait"]:
            source = effective_methods(alias["trait"], symbols, forwarding, visiting)[0].get(alias["method"])
        if source:
            copy = dict(source)
            if alias["visibility"]:
                copy["visibility"] = alias["visibility"]
            methods[alias["alias"] or alias["method"]] = copy
    methods.update(node.get("documented_methods", {}))
    methods.update(node["methods"])
    for target in (forwarding or {}).get(name, []):
        forwarded, missing = effective_methods(target, symbols, forwarding, visiting)
        for method, signature in forwarded.items():
            if signature["visibility"] == "public" and not method.startswith("__"):
                methods.setdefault(method, dict(signature, forwarded_from=target))
        unresolved.extend(missing)
    return methods, sorted(set(unresolved))
