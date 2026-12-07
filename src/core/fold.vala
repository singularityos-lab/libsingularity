namespace Singularity {

    public enum FoldPosture {
        UNFOLDABLE,
        CLOSED,
        HALF_OPEN,
        FLAT,
        TENT,
        FOLDED_BACK;

        public string to_id() {
            switch (this) {
                case CLOSED: return "closed";
                case HALF_OPEN: return "half-open";
                case FLAT: return "flat";
                case TENT: return "tent";
                case FOLDED_BACK: return "folded-back";
                default: return "unfoldable";
            }
        }

        public bool is_open() {
            return this == HALF_OPEN || this == FLAT || this == TENT || this == FOLDED_BACK;
        }

        public bool is_tablet() {
            return this == TENT || this == FOLDED_BACK;
        }
    }

    public class FoldScreen : Object {
        public const string BUILTIN = "builtin";

        public string connector { get; construct; }
        public int long_side { get; construct; }
        public int short_side { get; construct; }

        public FoldScreen(string connector, int width, int height) {
            Object(connector: connector,
                long_side: int.max(width, height),
                short_side: int.min(width, height));
        }

        public bool matches(string name, int width, int height) {
            if (connector == BUILTIN) return FoldDescription.is_builtin(name);
            if (connector != "" && connector == name) return true;
            if (long_side <= 0) return false;
            return int.max(width, height) == long_side && int.min(width, height) == short_side;
        }

        internal static FoldScreen? from_json(Json.Object? node) {
            if (node == null) return null;
            string name = node.has_member("connector") ? node.get_string_member("connector") : "";
            int width = 0;
            int height = 0;
            if (node.has_member("size")) {
                string[] parts = node.get_string_member("size").split("x");
                if (parts.length == 2) {
                    width = int.parse(parts[0]);
                    height = int.parse(parts[1]);
                }
            }
            if (name == "" && (width <= 0 || height <= 0)) return null;
            return new FoldScreen(name, width, height);
        }
    }

    public class FoldDescription : Object {
        public string id { get; construct; }
        public FoldScreen inner { get; construct; }
        public FoldScreen? cover { get; construct; }
        public bool hinge_splits_long_side { get; construct; }
        public bool convertible { get; construct; }
        public bool clamshell { get; construct; }

        public FoldDescription(string id, FoldScreen inner, FoldScreen? cover, bool hinge_splits_long_side,
                bool convertible = false, bool clamshell = false) {
            Object(id: id, inner: inner, cover: cover, hinge_splits_long_side: hinge_splits_long_side,
                convertible: convertible, clamshell: clamshell);
        }

        public static FoldDescription for_convertible() {
            return new FoldDescription("convertible", new FoldScreen(FoldScreen.BUILTIN, 0, 0), null, false, true);
        }

        public static FoldDescription? from_json(Json.Object node) {
            var inner = FoldScreen.from_json(node.has_member("inner") ? node.get_object_member("inner") : null);
            if (inner == null) return null;
            var cover = FoldScreen.from_json(node.has_member("cover") ? node.get_object_member("cover") : null);
            string hinge = node.has_member("hinge") ? node.get_string_member("hinge") : "splits-long-side";
            string id = node.has_member("id") ? node.get_string_member("id") : "";
            string kind = node.has_member("kind") ? node.get_string_member("kind") : "foldable";
            return new FoldDescription(id, inner, cover, hinge != "splits-short-side", kind == "convertible",
                kind == "clamshell");
        }

        public static FoldDescription? pick(string catalog, string[] compatibles, string product, string model = "") {
            var parser = new Json.Parser();
            try {
                parser.load_from_data(catalog);
            } catch (Error e) {
                return null;
            }
            var root = parser.get_root();
            if (root == null) return null;
            if (root.get_node_type() == Json.NodeType.OBJECT) {
                var single = root.get_object();
                if (!single.has_member("match")) return from_json(single);
                return matches(single, compatibles, product, model) ? from_json(single) : null;
            }
            if (root.get_node_type() != Json.NodeType.ARRAY) return null;
            foreach (var element in root.get_array().get_elements()) {
                if (element.get_node_type() != Json.NodeType.OBJECT) continue;
                var entry = element.get_object();
                if (matches(entry, compatibles, product, model)) return from_json(entry);
            }
            return null;
        }

        private static bool matches(Json.Object entry, string[] compatibles, string product, string model) {
            if (!entry.has_member("match")) return false;
            var match = entry.get_object_member("match");
            if (match.has_member("compatible")) {
                foreach (var wanted in match.get_array_member("compatible").get_elements()) {
                    string value = wanted.get_string();
                    foreach (string seen in compatibles) {
                        if (seen == value) return true;
                    }
                }
            }
            if (match.has_member("product") && product != "") {
                foreach (var wanted in match.get_array_member("product").get_elements()) {
                    if (wanted.get_string() == product) return true;
                }
            }
            if (match.has_member("model") && model != "") {
                foreach (var wanted in match.get_array_member("model").get_elements()) {
                    if (model_matches(model, wanted.get_string())) return true;
                }
            }
            return false;
        }

        public static bool model_matches(string model, string wanted) {
            if (wanted == "" || !model.has_prefix(wanted)) return false;
            if (model.length == wanted.length) return true;
            char next = model[wanted.length];
            return !next.isalnum();
        }

        public bool is_inner(string connector, int width, int height) {
            return inner.matches(connector, width, height);
        }

        public bool is_cover(string connector, int width, int height) {
            if (cover != null) return cover.matches(connector, width, height);
            return !is_inner(connector, width, height) && is_builtin(connector);
        }

        public bool hinge_is_vertical(int width, int height) {
            bool landscape = width >= height;
            return landscape == hinge_splits_long_side;
        }

        public static bool is_builtin(string connector) {
            return connector.has_prefix("eDP") || connector.has_prefix("LVDS") ||
                connector.has_prefix("DSI") || connector.has_prefix("Unknown");
        }
    }

    public class Fold : Object {
        public const string CATALOG_ENV = "SINTY_FOLD_CATALOG";
        public const string ANGLE_PROPERTY = "HingeAngle";
        public const double CLOSED_BELOW = 30.0;
        public const double FLAT_FROM = 150.0;
        public const double TENT_FROM = 200.0;
        public const double TENT_UNTIL = 330.0;
        public const string TABLET_PROPERTY = "TabletMode";

        private const string OVERRIDE_PATH = "/etc/sinty/fold.json";
        private const string UPOWER_NAME = "org.freedesktop.UPower";
        private const string UPOWER_PATH = "/org/freedesktop/UPower";
        private const string POWER_NAME = "dev.sinty.Power1";
        private const string POWER_PATH = "/dev/sinty/Power1";

        private static Fold? _default = null;
        private DBusConnection? system = null;
        private bool closed = false;
        private double angle = -1;
        private bool tablet = false;

        public FoldDescription? description { get; private set; default = null; }
        public FoldPosture posture { get; private set; default = FoldPosture.UNFOLDABLE; }

        public bool foldable {
            get { return description != null; }
        }

        public double hinge_angle {
            get { return angle; }
        }

        public bool convertible {
            get { return description != null && description.convertible; }
        }

        public signal void changed(FoldPosture previous);

        public static Fold get_default() {
            if (_default == null) _default = new Fold();
            return _default;
        }

        construct {
            description = load_description();
            if (description == null) return;
            posture = posture_for(false, -1, false);
            watch.begin();
        }

        public static FoldPosture posture_for(bool lid_closed, double hinge_angle, bool tablet_mode) {
            if (lid_closed) return FoldPosture.CLOSED;
            if (hinge_angle < 0) return tablet_mode ? FoldPosture.FOLDED_BACK : FoldPosture.FLAT;
            if (hinge_angle < CLOSED_BELOW) return FoldPosture.CLOSED;
            if (hinge_angle < FLAT_FROM) return FoldPosture.HALF_OPEN;
            if (hinge_angle < TENT_FROM) return FoldPosture.FLAT;
            if (hinge_angle < TENT_UNTIL) return FoldPosture.TENT;
            return FoldPosture.FOLDED_BACK;
        }

        public static FoldDescription? load_description() {
            string? path = Environment.get_variable(CATALOG_ENV);
            string[] sources = {};
            if (path != null && path != "") {
                sources += path;
            } else {
                sources += OVERRIDE_PATH;
                foreach (string dir in Environment.get_system_data_dirs()) {
                    sources += Path.build_filename(dir, "singularity", "folds.json");
                }
            }
            string[] compatibles = read_compatibles();
            string product = read_line("/sys/class/dmi/id/product_name");
            string model = read_line("/proc/device-tree/model");
            foreach (string source in sources) {
                string contents;
                try {
                    if (!FileUtils.get_contents(source, out contents)) continue;
                } catch (Error e) {
                    continue;
                }
                var found = FoldDescription.pick(contents, compatibles, product, model);
                if (found != null) return found;
            }
            if (path != null && path != "") return null;
            return is_convertible_chassis(read_line("/sys/class/dmi/id/chassis_type")) ? FoldDescription.for_convertible() : null;
        }

        public static bool is_convertible_chassis(string chassis_type) {
            return chassis_type == "31" || chassis_type == "32";
        }

        private static string[] read_compatibles() {
            uint8[] raw;
            try {
                if (!FileUtils.get_data("/proc/device-tree/compatible", out raw)) return {};
            } catch (Error e) {
                return {};
            }
            string[] found = {};
            var current = new StringBuilder();
            foreach (uint8 b in raw) {
                if (b == 0) {
                    if (current.len > 0) found += current.str;
                    current.truncate(0);
                    continue;
                }
                current.append_c((char) b);
            }
            if (current.len > 0) found += current.str;
            return found;
        }

        private static string read_line(string path) {
            string contents;
            try {
                if (!FileUtils.get_contents(path, out contents)) return "";
            } catch (Error e) {
                return "";
            }
            return contents.strip();
        }

        public static int monitor_width(Gdk.Monitor monitor) {
            return (int) Math.round(monitor.get_geometry().width * monitor.get_scale());
        }

        public static int monitor_height(Gdk.Monitor monitor) {
            return (int) Math.round(monitor.get_geometry().height * monitor.get_scale());
        }

        public bool is_inner(Gdk.Monitor? monitor) {
            if (description == null || monitor == null) return false;
            return description.is_inner(monitor.get_connector() ?? "", monitor_width(monitor), monitor_height(monitor));
        }

        public bool is_cover(Gdk.Monitor? monitor) {
            if (description == null || monitor == null) return false;
            return description.is_cover(monitor.get_connector() ?? "", monitor_width(monitor), monitor_height(monitor));
        }

        public bool hinge_crosses(Gdk.Monitor? monitor) {
            return is_inner(monitor) && !convertible && posture == FoldPosture.HALF_OPEN;
        }

        public bool clamshell {
            get { return description != null && description.clamshell; }
        }

        public bool wants_glance(Gdk.Monitor? monitor) {
            return clamshell && is_cover(monitor);
        }

        public bool wants_tablet(Gdk.Monitor? monitor) {
            if (clamshell || !is_inner(monitor)) return false;
            return !convertible || posture.is_tablet();
        }

        public bool hinge_offset(Gtk.Widget widget, out int offset) {
            offset = 0;
            var monitor = FormFactor.monitor_of(widget);
            if (monitor == null || !hinge_crosses(monitor) || !hinge_is_vertical(monitor)) return false;
            var root = widget.get_root() as Gtk.Window;
            if (root == null || !(root.maximized || root.fullscreened)) return false;
            Graphene.Point origin;
            if (!widget.compute_point(root, Graphene.Point() { x = 0, y = 0 }, out origin)) return false;
            int at = monitor.get_geometry().width / 2 - (int) Math.round(origin.x);
            if (at <= 0 || at >= widget.get_width()) return false;
            offset = at;
            return true;
        }

        public bool tabletop(Gtk.Widget widget, out int offset) {
            offset = 0;
            var monitor = FormFactor.monitor_of(widget);
            if (monitor == null || !hinge_crosses(monitor) || hinge_is_vertical(monitor)) return false;
            var root = widget.get_root() as Gtk.Window;
            if (root == null || !(root.maximized || root.fullscreened)) return false;
            Graphene.Point origin;
            if (!widget.compute_point(root, Graphene.Point() { x = 0, y = 0 }, out origin)) return false;
            int at = monitor.get_geometry().height / 2 - (int) Math.round(origin.y);
            if (at <= 0 || at >= widget.get_height()) return false;
            offset = at;
            return true;
        }

        public bool hinge_is_vertical(Gdk.Monitor monitor) {
            var area = monitor.get_geometry();
            return description != null && description.hinge_is_vertical(area.width, area.height);
        }

        private async void watch() {
            try {
                system = yield Bus.get(BusType.SYSTEM);
            } catch (Error e) {
                return;
            }
            system.signal_subscribe(UPOWER_NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                UPOWER_PATH, null, DBusSignalFlags.NONE, () => refresh.begin());
            system.signal_subscribe(POWER_NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                POWER_PATH, null, DBusSignalFlags.NONE, () => refresh.begin());
            yield refresh();
        }

        private async Variant? property(string name, string path, string iface, string key) {
            try {
                var reply = yield system.call(name, path, "org.freedesktop.DBus.Properties", "Get",
                    new Variant("(ss)", iface, key), new VariantType("(v)"), DBusCallFlags.NO_AUTO_START, 5000);
                return reply.get_child_value(0).get_variant();
            } catch (Error e) {
                return null;
            }
        }

        private async void refresh() {
            var lid = yield property(UPOWER_NAME, UPOWER_PATH, UPOWER_NAME, "LidIsClosed");
            var hinge = yield property(POWER_NAME, POWER_PATH, POWER_NAME, ANGLE_PROPERTY);
            var switched = yield property(POWER_NAME, POWER_PATH, POWER_NAME, TABLET_PROPERTY);
            bool now_closed = lid != null && lid.is_of_type(VariantType.BOOLEAN) && lid.get_boolean();
            double now_angle = hinge != null && hinge.is_of_type(VariantType.DOUBLE) ? hinge.get_double() : -1;
            bool now_tablet = switched != null && switched.is_of_type(VariantType.BOOLEAN) && switched.get_boolean();
            update(now_closed, now_angle, now_tablet);
        }

        public void update(bool lid_closed, double hinge_angle, bool tablet_mode = false) {
            if (description == null) return;
            closed = lid_closed;
            angle = hinge_angle;
            tablet = tablet_mode;
            var next = posture_for(closed, angle, tablet);
            if (next == posture) return;
            var previous = posture;
            posture = next;
            changed(previous);
        }
    }
}
