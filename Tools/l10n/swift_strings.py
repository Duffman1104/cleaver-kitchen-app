"""Finds the user-facing string literals in Swift sources the way Xcode's
string extraction sees them, and turns each into its String Catalog key
(interpolations become %@ / %lld / %lf). Used by build_catalogs.py and
check_catalogs.py (L10N-ES). Pure Python 3, no dependencies."""
import os
import re

# Calls whose first unlabeled argument is a LocalizedStringKey / LocalizedStringResource.
LSK_CALLS = {
    "Text", "Button", "Label", "Section", "Toggle", "Picker", "TextField", "SecureField",
    "DatePicker", "Stepper", "Link", "Menu", "NavigationLink", "LabeledContent", "ProgressView",
    "ContentUnavailableView", "ShareLink", "DisclosureGroup", "GroupBox", "Tab", "ControlGroup",
    "navigationTitle", "alert", "confirmationDialog", "accessibilityLabel", "accessibilityHint",
    "accessibilityValue", "help", "badge", "LocalizedStringResource", "IntentDialog",
    "TypeDisplayRepresentation", "DisplayRepresentation", "AppShortcut", "PasteButton", "Slider",
    "MultiDatePicker", "ColorPicker", "Gauge", "TextEditor", "accessibilityAction",
    "configurationDisplayName", "description", "navigationSubtitle",
    # app helpers that take LocalizedStringKey (see their declarations)
    "IntentDescription", "needsValueError", "Summary",
}
# App helpers whose every string-literal argument is a LocalizedStringKey.
HELPER_ALL_ARGS = {"timelineRow", "step", "brandRow"}
# Calls with specific LocalizedStringKey / LocalizedStringResource labels.
CALL_LABELS = {
    "NewStoreSheet": {"title", "actionTitle"},
    "Parameter": {"title", "requestValueDialog", "description"},
    "AppShortcut": {"shortTitle"},
}
# Labeled arguments that are LocalizedStringKey / LocalizedStringResource.
LSK_LABELS = {
    "localized", "title", "prompt", "dialog", "description", "subtitle", "message",
    "titleKey", "label", "named", "accessibilityLabel", "short", "systemImage_never",
}
ALWAYS_LABELS = {"localized"}  # any call
TITLE_LABEL_CALLS = {
    "Parameter", "Button", "alert", "confirmationDialog", "searchable", "DisplayRepresentation",
    "TypeDisplayRepresentation", "IntentDescription", "Label", "Toggle", "ContentUnavailableView",
    "AppShortcut", "Section", "TextField", "result", "requestValue", "requestConfirmation",
    "needsValueError", "IntentDialog", "Picker", "accessibilityAction", "ShareLink", "navigationTitle",
}
LSK_TYPES = re.compile(r"(:\s*\[?\s*(LocalizedStringKey|LocalizedStringResource|IntentDialog|TypeDisplayRepresentation)\s*\]?|->\s*(some\s+)?\[?(LocalizedStringKey|LocalizedStringResource|IntentDialog)\]?)")

FMT_INT = "%lld"
FMT_STR = "%@"
FMT_DBL = "%lf"


def lex_literals(src):
    """Yields (start, end, parts) for each string literal. parts is a list of
    ('t', text) and ('i', expression-source) pieces."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if c == '#' and re.match(r'#+"', src[i:]):
            hashes = re.match(r'#+', src[i:]).group(0)
            start = i
            i += len(hashes)
            multi = src.startswith('"""', i)
            q = '"""' if multi else '"'
            i += len(q)
            close = q + hashes
            j = src.find(close, i)
            yield start, j + len(close), [("t", src[i:j])], True
            i = j + len(close)
            continue
        if c == '"':
            start = i
            multi = src.startswith('"""', i)
            q = '"""' if multi else '"'
            i += len(q)
            parts, buf = [], []
            while i < n:
                if src.startswith(q, i):
                    i += len(q)
                    break
                ch = src[i]
                if ch == "\\":
                    nxt = src[i + 1]
                    if nxt == "(":
                        depth, j = 1, i + 2
                        while depth:
                            if src[j] == '"':
                                # nested literal inside interpolation
                                k = j + 1
                                while src[k] != '"':
                                    k += 2 if src[k] == "\\" else 1
                                j = k + 1
                                continue
                            if src[j] == "(":
                                depth += 1
                            elif src[j] == ")":
                                depth -= 1
                            j += 1
                        if buf:
                            parts.append(("t", "".join(buf)))
                            buf = []
                        parts.append(("i", src[i + 2 : j - 1]))
                        i = j
                        continue
                    if nxt == "u":
                        m = re.match(r"\\u\{([0-9a-fA-F]+)\}", src[i:])
                        buf.append(chr(int(m.group(1), 16)))
                        i += len(m.group(0))
                        continue
                    buf.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}.get(nxt, nxt))
                    i += 2
                    continue
                buf.append(ch)
                i += 1
            if buf:
                parts.append(("t", "".join(buf)))
            if multi:
                parts = dedent_multiline(parts)
            yield start, i, parts, False
            continue
        i += 1


def dedent_multiline(parts):
    text = "".join(p[1] if p[0] == "t" else "\x00" for p in parts)
    lines = text.split("\n")
    if lines and lines[0].strip() == "":
        lines = lines[1:]
    indent = len(lines[-1]) if lines and lines[-1].strip() == "" else 0
    if lines and lines[-1].strip() == "":
        lines = lines[:-1]
    text = "\n".join(l[indent:] for l in lines)
    out, it = [], iter([p for p in parts if p[0] == "i"])
    for seg in re.split(r"(\x00)", text):
        if seg == "\x00":
            out.append(next(it))
        elif seg:
            out.append(("t", seg))
    return out


def enclosing_call(src, pos):
    """Name of the call whose argument list contains pos, the label of the
    argument pos sits in (or None), and whether it's the first argument."""
    depth, i = 0, pos - 1
    arg_start = pos
    first = True
    while i >= 0:
        c = src[i]
        if c in ")]}":
            depth += 1
        elif c in "([{":
            if depth == 0:
                if c != "(":
                    return ("[" if c == "[" else "{"), None, first, i
                break
            depth -= 1
        elif c == "," and depth == 0:
            first = False
            if arg_start == pos:
                arg_start = i + 1
        elif c == '"' and depth == 0:
            # skip over earlier literals in the same argument list
            j = i - 1
            while j >= 0 and not (src[j] == '"' and src[j - 1] != "\\"):
                j -= 1
            i = j
        i -= 1
    if i < 0:
        return None, None, first, -1
    if arg_start == pos:
        arg_start = i + 1
    m = re.search(r"([A-Za-z_][A-Za-z0-9_]*)\s*(<[^<>]*>)?\s*$", src[:i])
    name = m.group(1) if m else None
    arg = src[arg_start:pos]
    lm = re.match(r"\s*([A-Za-z_][A-Za-z0-9_]*)\s*:", arg)
    label = lm.group(1) if lm and not re.match(r"\s*[A-Za-z_][A-Za-z0-9_]*\s*:\s*:", arg) else None
    return name, label, first, i


INT_HINTS = re.compile(r"(count|Count|number|Number|index|Index|minutes|Minutes|seconds|Seconds|hours|Hours|days|Days|step|Step|total|Total|limit|Limit|^n$|^i$|remaining|Remaining|added|skipped|restored|kept|removed|missing|left|leftOut|mains|sides|items|dishes|steps|times|quantity_int|more|others|extra|position|week|weeks|months|years|code|status|value|amount|low|high|whole|remainder|planned|tagged|recipesCount|copies)")
STR_HINTS = re.compile(r"(name|Name|title|Title|label|Label|text|Text|message|Message|description|Description|store|Store|item|Item|clock|time\(|formatted|string|String|dish|Dish|url|host|Host|reason|joined|list|List|recipe|Recipe|day|Day|date|Date|unit|Unit|query|phrase|tail|price|Price|period|kind|course)")


# Interpolations whose type the name alone doesn't give away.
KNOWN_TYPES = {
    "FreeTier.recipeLimit": FMT_INT, "CookPlanLimits.freeDishLimit": FMT_INT, "deleting": FMT_INT,
    "protected": FMT_INT, "shared": FMT_INT, "status.rawValue": FMT_INT, "rangeMax": FMT_INT,
    "counts[tag] ?? 0": FMT_INT, "draft.servings ?? 4": FMT_INT, "recipe.rating ?? 0": FMT_INT,
    "desiredServings": FMT_INT, "prep": FMT_INT, "cook": FMT_INT, "mins": FMT_INT,
    "emptyDaysThisWeek": FMT_INT, "Self.minutesText(manualMinutes)": FMT_STR, "number": FMT_INT,
    "id": FMT_STR, "title": FMT_STR, "count": FMT_INT, "extra": FMT_INT, "cookingTime": FMT_STR,
    "serveTime": FMT_STR, "time": FMT_STR, "day": FMT_STR, "shown": FMT_STR, "list": FMT_STR,
    "dishes": FMT_STR, "price": FMT_STR, "lengthLabel": FMT_STR, "letter": FMT_STR,
}


def guess_format(expr, overrides):
    e = expr.strip()
    if e in overrides:
        return overrides[e]
    if e in KNOWN_TYPES:
        return KNOWN_TYPES[e]
    if re.search(r"[+-]\s*1$", e):
        return FMT_INT
    if re.search(r"(\.formatted\(|String\(|\.description|\.joined|\.lowercased|\.capitalized|Style\.|L10n\.|\.localized|\.title\b|\.name\b|\.label\b|\.displayName|\.text\b|\.clock|Date|\.uppercased|ListFormatter)", e):
        return FMT_STR
    if re.search(r"(\.count\b|Int\(|\.seconds\b|Seconds\b|Minutes\b|\bcount\b|\bminutes\b|\bhours\b|\bdays\b)", e):
        return FMT_INT
    last = re.split(r"[.\s]", e)[-1]
    if INT_HINTS.search(last) and not STR_HINTS.search(last):
        return FMT_INT
    return FMT_STR


def key_for(parts, overrides, intent_style=False):
    out, n_args = [], 0
    for kind, val in parts:
        if kind == "t":
            out.append(val if intent_style else val.replace("%", "%%"))
        elif re.match(r"\s*\\?\.\$?(\w+)\s*$", val) and ("$" in val or "applicationName" in val):
            out.append("${" + re.match(r"\s*\\?\.\$?(\w+)", val).group(1) + "}")
        else:
            out.append(guess_format(val, overrides))
            n_args += 1
    key = "".join(out)
    return key, n_args


def declared_lsk_ranges(src):
    """Byte ranges of bodies whose literals are LocalizedStringKey because of a
    declared type: `var x: LocalizedStringKey { ... }`, `-> LocalizedStringKey`,
    `let titles: [LocalizedStringKey] = [ ... ]`, `title: LocalizedStringResource = "..."`."""
    ranges = []
    for m in LSK_TYPES.finditer(src):
        j = m.end()
        # skip "= " or whitespace up to { [ or "
        k = j
        while k < len(src) and src[k] in " \t":
            k += 1
        if k < len(src) and src[k] == "=":
            k += 1
            while src[k] in " \t\n":
                k += 1
        if k < len(src) and src[k] in "{[":
            open_c = src[k]
            close_c = "}" if open_c == "{" else "]"
            depth, e = 0, k
            while e < len(src):
                if src[e] == open_c:
                    depth += 1
                elif src[e] == close_c:
                    depth -= 1
                    if depth == 0:
                        break
                e += 1
            ranges.append((k, e))
        elif k < len(src) and src[k] in '"#':
            ranges.append((k, k + 1))
    return ranges


def in_ranges(pos, ranges):
    return any(a <= pos <= b for a, b in ranges)


def extract_file(path, overrides=None, skip_debug=True):
    overrides = overrides or {}
    src = open(path, encoding="utf-8").read()
    debug_ranges = debug_blocks(src) if skip_debug else []
    lsk_ranges = declared_lsk_ranges(src)
    results = []
    for start, end, parts, raw in lex_literals(src):
        if in_ranges(start, debug_ranges):
            continue
        text_only = "".join(p[1] for p in parts if p[0] == "t")
        if not re.search(r"[A-Za-z]", text_only) and not any(p[0] == "i" for p in parts):
            continue
        name, label, first, open_pos = enclosing_call(src, start)
        while name in (None, "return", "if", "guard", "case", "in", "else") and open_pos > 0 and src[open_pos] == "(":
            # a parenthesised sub-expression (ternary): use the call around it
            name, label, first, open_pos = enclosing_call(src, open_pos)
        in_phrases = re.search(r"phrases:\s*\[[^\]]*$", src[max(0, start - 400):start]) is not None
        if in_phrases:
            continue
        before = src[max(0, start - 40):start]
        localizable, comment = False, None
        if label in ALWAYS_LABELS:
            localizable = True
        elif name in LSK_CALLS and label is None and first:
            localizable = True
        elif label in ("title", "dialog", "description", "message", "prompt", "subtitle", "titleKey") and name in TITLE_LABEL_CALLS:
            localizable = True
        elif name in HELPER_ALL_ARGS and label is None:
            localizable = True
        elif name in CALL_LABELS and label in CALL_LABELS[name]:
            localizable = True
        elif in_ranges(start, lsk_ranges):
            localizable = True
        if re.search(r"verbatim:\s*$", before) or re.search(r"(comment|table|bundle|forResource|withExtension|systemImage|systemName|image|named|id|key|forKey|identifier|kind|value|in)\s*:\s*$", before):
            localizable = False
        if not localizable:
            continue
        # comment: look for `comment: "..."` right after this literal in the same call
        after = src[end:end + 300]
        cm = re.match(r'\s*,\s*comment:\s*"((?:[^"\\]|\\.)*)"', after)
        if cm:
            comment = cm.group(1).encode().decode("unicode_escape").encode("latin-1").decode("utf-8")
        key, n_args = key_for(parts, overrides, intent_style=(name == "Summary"))
        line = src.count("\n", 0, start) + 1
        results.append({"key": key, "comment": comment, "file": path, "line": line, "start": start, "args": n_args,
                        "call": name, "label": label, "exprs": [p[1] for p in parts if p[0] == "i"]})
    return results


def debug_blocks(src):
    """Ranges inside `#if DEBUG ... #endif` (screenshot / hero tooling)."""
    ranges, stack = [], []
    for m in re.finditer(r"^\s*#(if|elseif|else|endif)\b(.*)$", src, re.M):
        kind, cond = m.group(1), m.group(2).strip()
        if kind == "if":
            stack.append((cond, m.end()))
        elif kind in ("else", "elseif") and stack:
            cond0, s = stack.pop()
            if cond0 == "DEBUG":
                ranges.append((s, m.start()))
            stack.append(("!" + cond0 if kind == "else" else cond, m.end()))
        elif kind == "endif" and stack:
            cond0, s = stack.pop()
            if cond0 == "DEBUG":
                ranges.append((s, m.start()))
    return ranges


def swift_files(roots, exclude=()):
    for root in roots:
        for dp, _, fs in os.walk(root):
            for f in sorted(fs):
                p = os.path.join(dp, f)
                if f.endswith(".swift") and not any(x in p for x in exclude):
                    yield p


def extract_phrases(path):
    """App Shortcut phrases (AppShortcuts.xcstrings keys, `${name}` style)."""
    src = open(path, encoding="utf-8").read()
    out = []
    for start, end, parts, raw in lex_literals(src):
        if re.search(r"phrases:\s*\[[^\]]*$", src[max(0, start - 400):start]):
            key, _ = key_for(parts, {}, intent_style=True)
            out.append({"key": key, "file": path, "line": src.count("\n", 0, start) + 1})
    return out
