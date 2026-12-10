namespace Singularity.Style {

    public class SystemTheme {
        public const string NAME = "Singularity";

        private const string[] SCHEMES = { "light", "dark", "hc", "hc-dark" };
        private const string[] GTK4_FILES = { "gtk.css", "gtk-dark.css", "gtk-hc.css", "gtk-hc-dark.css" };
        private const string AUTO_KEY = "auto-gtk-theming";
        private const string ICON_KEY = "icon-theme";
        private const string[] GLASS_KEYS = { "background-effect", "dink" };
        private const string GLASS_SUFFIX = "-glass";
        private const string GLASS_CSS = """
window.background:not(.singularity-app):not(.popup):not(.tooltip) { background-color: alpha(@window_bg, 0.82); }
window:not(.singularity-app) headerbar { background-color: alpha(@toolbar_bg, 0.55); }
""";

        private static bool following = false;
        private static uint pending = 0;
        private static GLib.Settings? desktop = null;

        public static void follow() {
            if (following) return;
            following = true;
            desktop = Core.safe_settings(Runtime.desktop_settings_schema);
            StyleManager.get_default().recolored.connect(schedule);
            ThemeMode.get_default().changed.connect(schedule);
            Accessibility.AccessibilityManager.get_default().high_contrast_changed.connect(() => schedule());
            if (desktop != null && desktop.settings_schema.has_key(AUTO_KEY))
                desktop.changed[AUTO_KEY].connect(() => schedule());
            if (desktop != null && desktop.settings_schema.has_key(ICON_KEY))
                desktop.changed[ICON_KEY].connect(() => schedule());
            foreach (unowned string key in GLASS_KEYS) {
                if (desktop != null && desktop.settings_schema.has_key(key))
                    desktop.changed[key].connect(() => schedule());
            }
            schedule();
        }

        private static void schedule() {
            if (pending != 0) return;
            pending = Idle.add(() => {
                pending = 0;
                var style = StyleManager.get_default();
                bool auto = desktop == null || !desktop.settings_schema.has_key(AUTO_KEY) || desktop.get_boolean(AUTO_KEY);
                sync(ThemeMode.get_default().app_dark(), Accessibility.AccessibilityManager.get_default().high_contrast,
                     auto, style.accent_hex, style.accent_fg_hex,
                     BackgroundEffect.read(desktop) != BackgroundEffectMode.DISABLED);
                return Source.REMOVE;
            });
        }

        public static void set_theme_name(string version, string name) {
            write_settings(version, name, null);
        }

        public static void sync(bool dark, bool high_contrast, bool singularity_theme,
                                string accent_hex, string accent_fg_hex, bool glass = false) {
            var iface = Core.safe_settings("org.gnome.desktop.interface");
            if (iface != null) {
                iface.set_string("color-scheme", dark ? "prefer-dark" : "default");
                sync_accent_name(iface, accent_hex);
            }

            string? theme = null;
            if (singularity_theme) {
                theme = publish(scheme_of(dark, high_contrast), accent_hex, accent_fg_hex, glass && !high_contrast);
                if (iface != null && iface.get_string("gtk-theme") != theme) iface.set_string("gtk-theme", theme);
            }
            string icons = icon_theme(StyleManager.get_default().icon_accent);
            if (iface != null && iface.get_string("icon-theme") != icons) iface.set_string("icon-theme", icons);
            write_settings("gtk-3.0", theme, icons);
            write_settings("gtk-4.0", theme, icons);
        }

        private static string icon_theme(string accent_hex) {
            string chosen = StyleManager.BRAND_ICON_THEME;
            if (desktop != null && desktop.settings_schema.has_key(ICON_KEY)) {
                string value = desktop.get_string(ICON_KEY);
                if (value != "") chosen = value;
            }
            return StyleManager.resolve_icon_theme_for(chosen, accent_hex);
        }

        public static string publish(string scheme, string accent_hex, string accent_fg_hex, bool glass = false) {
            string themes = Path.build_filename(Environment.get_user_data_dir(), "themes");
            string accent = accent_hex.down();
            string name = "%s-%s-%s%s".printf(NAME, accent.replace("#", ""), scheme, glass ? GLASS_SUFFIX : "");
            remove_stale(themes, name);

            string? base_dir = find_base();
            if (base_dir == null) return NAME;
            string colors = "\n@define-color accent_color %s;\n@define-color accent_fg_color %s;\n"
                .printf(accent, accent_fg_hex.down()) + (glass ? GLASS_CSS : "");
            try {
                string dir = Path.build_filename(themes, name);
                DirUtils.create_with_parents(Path.build_filename(dir, "gtk-4.0"), 0755);
                DirUtils.create_with_parents(Path.build_filename(dir, "gtk-3.0"), 0755);
                for (int i = 0; i < GTK4_FILES.length; i++) {
                    string sheet = i == 0 ? scheme : SCHEMES[i];
                    FileUtils.set_contents(Path.build_filename(dir, "gtk-4.0", GTK4_FILES[i]),
                        sheet_of(base_dir, "gtk-4.0", "singularity-%s.css".printf(sheet)) + colors);
                }
                bool dark = scheme.has_suffix("dark");
                FileUtils.set_contents(Path.build_filename(dir, "gtk-3.0", "gtk.css"),
                    sheet_of(base_dir, "gtk-3.0", dark ? "gtk-dark.css" : "gtk.css") + colors);
                FileUtils.set_contents(Path.build_filename(dir, "gtk-3.0", "gtk-dark.css"),
                    sheet_of(base_dir, "gtk-3.0", "gtk-dark.css") + colors);
                FileUtils.set_contents(Path.build_filename(dir, "index.theme"),
                    "[Desktop Entry]\nType=X-GNOME-Metatheme\nName=%s\nHidden=true\n".printf(name));
            } catch (Error e) {
                warning("system theme: cannot write %s: %s", name, e.message);
                return NAME;
            }
            return name;
        }

        private static void sync_accent_name(GLib.Settings iface, string accent_hex) {
            if (!iface.settings_schema.has_key("accent-color")) return;
            string hex = accent_hex.down();
            for (int i = 0; i < Palette.ACCENT_HEXES.length; i++) {
                if (Palette.ACCENT_HEXES[i].down() != hex) continue;
                if (iface.get_string("accent-color") != Palette.ACCENT_NAMES[i])
                    iface.set_string("accent-color", Palette.ACCENT_NAMES[i]);
                return;
            }
        }

        private static string scheme_of(bool dark, bool high_contrast) {
            if (high_contrast) return dark ? "hc-dark" : "hc";
            return dark ? "dark" : "light";
        }

        private static string sheet_of(string base_dir, string version, string file) throws Error {
            string contents;
            FileUtils.get_contents(Path.build_filename(base_dir, version, file), out contents);
            return contents;
        }

        private static string? find_base() {
            string[] dirs = { Environment.get_user_data_dir() };
            foreach (unowned string dir in Environment.get_system_data_dirs()) dirs += dir;
            foreach (unowned string dir in dirs) {
                string base_dir = Path.build_filename(dir, "themes", NAME);
                if (FileUtils.test(Path.build_filename(base_dir, "gtk-4.0", "singularity-light.css"), FileTest.EXISTS))
                    return base_dir;
            }
            return null;
        }

        private static void remove_stale(string themes, string keep) {
            Dir dir;
            try {
                dir = Dir.open(themes);
            } catch (FileError e) {
                return;
            }
            string in_use = "";
            var iface = Core.safe_settings("org.gnome.desktop.interface");
            if (iface != null) in_use = iface.get_string("gtk-theme");
            string? entry;
            while ((entry = dir.read_name()) != null) {
                if (entry == keep || entry == in_use || !is_variant(entry)) continue;
                remove_tree(Path.build_filename(themes, entry));
            }
        }

        private static bool is_variant(string entry) {
            if (!entry.has_prefix(NAME + "-")) return false;
            string rest = entry.substring(NAME.length + 1);
            if (rest.has_suffix(GLASS_SUFFIX)) rest = rest.substring(0, rest.length - GLASS_SUFFIX.length);
            int dash = rest.index_of_char('-');
            if (dash != 6 || !(rest.substring(dash + 1) in SCHEMES)) return false;
            for (int i = 0; i < dash; i++) {
                if (!rest[i].isxdigit()) return false;
            }
            return true;
        }

        private static void remove_tree(string path) {
            if (FileUtils.test(path, FileTest.IS_DIR) && !FileUtils.test(path, FileTest.IS_SYMLINK)) {
                try {
                    var dir = Dir.open(path);
                    string? entry;
                    while ((entry = dir.read_name()) != null) remove_tree(Path.build_filename(path, entry));
                } catch (FileError e) {
                    return;
                }
                DirUtils.remove(path);
                return;
            }
            FileUtils.remove(path);
        }

        private static void write_settings(string version, string? theme, string? icons) {
            string dir = Path.build_filename(Environment.get_user_config_dir(), version);
            string path = Path.build_filename(dir, "settings.ini");
            var file = new KeyFile();
            try {
                file.load_from_file(path, KeyFileFlags.KEEP_COMMENTS);
            } catch (Error e) {
                file = new KeyFile();
            }
            try {
                file.remove_key("Settings", "gtk-application-prefer-dark-theme");
            } catch (Error e) {
            }
            if (theme != null) file.set_string("Settings", "gtk-theme-name", theme);
            if (icons != null) file.set_string("Settings", "gtk-icon-theme-name", icons);
            try {
                DirUtils.create_with_parents(dir, 0755);
                file.save_to_file(path);
            } catch (Error e) {
                warning("system theme: cannot write %s: %s", path, e.message);
            }
        }
    }
}
