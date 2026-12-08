#!/usr/bin/env python3
import json
import os
import re
import sys

variant, out = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
style = os.path.dirname(here)
sheets = os.path.join(style, "sheets")
gtk3 = variant.startswith("gtk3-")
mode = variant[5:] if gtk3 else variant
dark = mode.endswith("dark")
hc = mode.startswith("hc")


def read(name, folder=sheets):
    with open(os.path.join(folder, name)) as f:
        return f.read()


palette = json.loads(read("palette.json", style))
scheme = palette["dark" if dark else "light"]
accent_hex = dict(palette["accents"])[palette["accent"]]

structure = (read("style.css")
             .replace("/* @button-defaults */", "")
             .replace("/* @singularity-button */", ""))
buttons = read("button-defaults.css") + "\n" + read("singularity-button.css")

tint = "mix(%s, @accent_color, 0.08)" % scheme["base"]
toolbar = "mix(%s, mix(%s, @accent_color, 0.05), %s)" % (
    scheme["base"], scheme["toolbar"], scheme["toolbar_alpha"])

accent = read("accent.css", style) + "\n" + read("accent-switch.css", style)
accent = (accent
          .replace("@define-color accent_color {HEX};", "@define-color accent_color %s;" % accent_hex)
          .replace("@define-color accent_fg_color {FG};", "@define-color accent_fg_color %s;" % palette["accent_fg"])
          .replace("{HEX}", "@accent_color")
          .replace("{FG}", "@accent_fg_color")
          .replace("{TINT}", tint)
          .replace("{TOOLBAR}", toolbar)
          .replace("{HOVER}", "mix(@accent_color, white, 0.15)")
          .replace("{ACTIVE}", "mix(@accent_color, black, 0.15)"))
accent = re.sub(r"\{A(\d\d)\}", lambda m: "alpha(@accent_color, 0.%s)" % m.group(1), accent)

tokens = read("style.%s.css" % ("dark" if dark else "light"))
css = "\n".join([tokens, accent, buttons, tokens, structure, accent])
if hc:
    css += "\n" + read("high-contrast.css")

css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
css = re.sub(r"\.singularity(?![\w-])", ".background", css)
css = css.replace(".singularity-bubble-button", "")
css = re.sub(r"(?<![\w-])\.singularity-app((?:\.[\w-]+)+)\s+\.singularity-app-frame(?![\w-])",
             r"window.csd\1:not(.singularity-app)", css)
css = re.sub(r"(?<![\w-])\.singularity-app-frame(?![\w-])", "window.csd:not(.singularity-app)", css)
css = re.sub(r"^\.singularity-content(?=\s*\{)",
             "window.background:not(.singularity-app) > *:not(.titlebar):not(decoration):not(popover)", css, flags=re.M)


def blocks(text):
    depth = 0
    start = 0
    head = ""
    for i, ch in enumerate(text):
        if ch == "{":
            if depth == 0:
                head = text[start:i].strip()
                body_start = i + 1
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                yield head, text[body_start:i]
                start = i + 1
        elif ch == ";" and depth == 0:
            yield text[start:i].strip(), None
            start = i + 1


GTK3_PROPS = {
    "-gtk-icon-size", "-gtk-icon-filter", "-gtk-icon-transform", "transform",
    "filter", "font-feature-settings", "font-variation-settings", "line-height",
    "text-shadow-color", "-gtk-dpi", "backdrop-filter", "border-spacing",
    "font-variant-numeric", "font-variant", "animation-fill-mode", "text-transform",
}

GTK3_SELECTORS = [
    (re.compile(r":focus-visible|:focus-within"), ":focus"),
    (re.compile(r"\s*>\s*contents\b"), ""),
    (re.compile(r"(entry|spinbutton)\s*>?\s*text(?![\w-])"), r"\1"),
    (re.compile(r":root\b"), ""),
]

GTK3_DROP = re.compile(
    r"(?<![\w-])(contents|placeholder|toast|popover\.menu\s+box|text\s*>\s*selection)\b|"
    r"\b(columnview|listview|gridview|picture|graphicsoffload|windowhandle|windowcontrols|"
    r"searchbar\s*>\s*revealer|popover\s*>\s*arrow|dropdown|label\.title|:drop\(|:backdrop\()"
)


def gtk3_selector(sel):
    for pattern, repl in GTK3_SELECTORS:
        sel = pattern.sub(repl, sel)
    if GTK3_DROP.search(sel):
        return None
    if re.search(r":not\([^)]*[ >+~]", sel):
        return None
    if ":has(" in sel or ":is(" in sel or ":where(" in sel:
        return None
    return sel.strip()


def gtk3_body(body):
    keep = []
    for decl in body.split(";"):
        decl = decl.strip()
        if not decl or ":" not in decl:
            continue
        prop, value = decl.split(":", 1)
        prop = prop.strip()
        if prop in GTK3_PROPS or prop.startswith("--") or "var(" in value or prop.startswith("animation") \
                or prop.startswith("transition"):
            continue
        keep.append("%s: %s" % (prop, value.strip()))
    return keep


rules = []
for head, body in blocks(css):
    if body is None:
        if head:
            rules.append(head + ";\n")
        continue
    if head.startswith("@"):
        if not gtk3:
            rules.append("%s {%s}\n" % (head, body))
        continue
    if not gtk3:
        rules.append("%s {%s}\n" % (head, body))
        continue
    sels = [s for s in (gtk3_selector(s) for s in head.split(",")) if s]
    decls = gtk3_body(body)
    if sels and decls:
        rules.append("%s {\n  %s;\n}\n" % (",\n".join(sels), ";\n  ".join(decls)))

if gtk3:
    with open(os.path.join(here, "gtk3-compat.css")) as f:
        rules.append(f.read())

with open(out, "w") as f:
    f.write("".join(rules))
