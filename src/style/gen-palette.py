#!/usr/bin/env python3
import json
import sys

source, out = sys.argv[1:3]
with open(source) as f:
    palette = json.load(f)

names = [name for name, _ in palette["accents"]]
hexes = [value for _, value in palette["accents"]]
default = dict(palette["accents"])[palette["accent"]]


def strings(values):
    return ", ".join('"%s"' % v for v in values)


with open(out, "w") as f:
    f.write("""namespace Singularity.Style {

    public class Palette {
        public const string[] ACCENT_NAMES = { %s };
        public const string[] ACCENT_HEXES = { %s };
        public const string ACCENT = "%s";
        public const string ACCENT_FG = "%s";
        public const string ACCENT_DARK_FG = "%s";
        public const string DARK_BASE = "%s";
        public const string LIGHT_BASE = "%s";
        public const string DARK_TOOLBAR = "%s";
        public const string LIGHT_TOOLBAR = "%s";
        public const double DARK_TOOLBAR_ALPHA = %s;
        public const double LIGHT_TOOLBAR_ALPHA = %s;
    }
}
""" % (strings(names), strings(hexes), default, palette["accent_fg"], palette["accent_dark_fg"],
       palette["dark"]["base"], palette["light"]["base"],
       palette["dark"]["toolbar"], palette["light"]["toolbar"],
       palette["dark"]["toolbar_alpha"], palette["light"]["toolbar_alpha"]))
