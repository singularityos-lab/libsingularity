namespace Singularity {

    public class ScreenTarget : Object {
        public string id { get; construct; }
        public string name { get; construct; }
        public string icon_name { get; construct; }
        public bool on_network { get; construct; }

        public ScreenTarget(string id, string name, string icon_name, bool on_network) {
            Object(id: id, name: name, icon_name: icon_name, on_network: on_network);
        }

        public string description() {
            if (on_network) return _("Shows the whole screen there");
            return _("Shows this desktop there after it accepts");
        }
    }

    public class ScreenTargets : Object {
        private const string CORE_NAME = "dev.sinty.Core1";
        private const string CORE_PATH = "/dev/sinty/Core1";
        private const string DEVICE_PREFIX = "nearby:";
        private const int64 SEARCH_FRESHNESS = 60 * 1000000;

        private static ScreenTargets? instance = null;
        private DBusConnection? system = null;
        private bool starting = false;
        private int64 searched_at = 0;
        private Gee.ArrayList<ScreenTarget> renderers = new Gee.ArrayList<ScreenTarget>();

        public bool searching { get; private set; default = false; }
        public string showing { get; private set; default = ""; }

        public signal void changed();
        public signal void failed(string reason);

        public static ScreenTargets get_default() {
            if (instance == null) instance = new ScreenTargets();
            return instance;
        }

        construct {
            var nearby = NearbyClient.get_default();
            nearby.changed.connect(() => changed());
            nearby.device_changed.connect(() => changed());
        }

        public async void start() {
            NearbyClient.get_default().start();
            if (system != null || starting) return;
            starting = true;
            try {
                system = yield Bus.get(BusType.SYSTEM);
            } catch (Error e) {
                warning("screens: %s", e.message);
                starting = false;
                return;
            }
            system.signal_subscribe(CORE_NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                CORE_PATH, null, DBusSignalFlags.NONE, () => refresh.begin());
            system.signal_subscribe(CORE_NAME, CORE_NAME, "RendererFailed", CORE_PATH, null,
                DBusSignalFlags.NONE, (conn, sender, path, iface, member, args) => {
                    failed(args.get_child_value(0).get_string());
                });
            starting = false;
            yield refresh();
        }

        public Gee.List<ScreenTarget> targets() {
            var result = new Gee.ArrayList<ScreenTarget>();
            foreach (var d in NearbyClient.get_default().devices) {
                if (!d.usable || !d.can_show_desktop_on) continue;
                result.add(new ScreenTarget(DEVICE_PREFIX + d.id, d.name, d.icon_name, false));
            }
            result.add_all(renderers);
            return result;
        }

        public bool is_showing(ScreenTarget target) {
            return target.on_network && target.id == showing;
        }

        public async void search() {
            yield start();
            if (system == null || searching) return;
            searched_at = GLib.get_monotonic_time();
            try {
                yield system.call(CORE_NAME, CORE_PATH, CORE_NAME, "FindRenderers", null,
                    null, DBusCallFlags.NONE, 10000);
            } catch (Error e) {
                warning("screens: %s", e.message);
            }
        }

        public void search_if_stale() {
            if (GLib.get_monotonic_time() - searched_at < SEARCH_FRESHNESS) return;
            search.begin();
        }

        public async void show(ScreenTarget target) {
            if (!target.on_network) {
                yield NearbyClient.get_default().simple("ShowDesktopOn",
                    new Variant("(s)", target.id.substring(DEVICE_PREFIX.length)));
                return;
            }
            yield start();
            if (system == null) return;
            try {
                yield system.call(CORE_NAME, CORE_PATH, CORE_NAME, "ShowOnRenderer",
                    new Variant("(s)", target.id), null, DBusCallFlags.NONE, 60000);
            } catch (Error e) {
                DBusError.strip_remote_error(e);
                failed(e.message);
            }
        }

        public async void stop() {
            if (system == null) return;
            try {
                yield system.call(CORE_NAME, CORE_PATH, CORE_NAME, "StopRenderer", null,
                    null, DBusCallFlags.NONE, 10000);
            } catch (Error e) {
                warning("screens: %s", e.message);
            }
        }

        private async void refresh() {
            if (system == null) return;
            Variant reply;
            try {
                reply = yield system.call(CORE_NAME, CORE_PATH, "org.freedesktop.DBus.Properties", "GetAll",
                    new Variant("(s)", CORE_NAME), new VariantType("(a{sv})"), DBusCallFlags.NONE, 5000);
            } catch (Error e) {
                return;
            }
            var props = reply.get_child_value(0);
            var busy = props.lookup_value("Searching", VariantType.BOOLEAN);
            searching = busy != null && busy.get_boolean();
            var shown = props.lookup_value("RendererShowing", VariantType.STRING);
            showing = shown != null ? shown.get_string() : "";
            renderers.clear();
            var found = props.lookup_value("Renderers", new VariantType("a(ss)"));
            if (found != null) {
                var each = found.iterator();
                string location, label;
                while (each.next("(ss)", out location, out label)) {
                    renderers.add(new ScreenTarget(location, label, "video-display-symbolic", true));
                }
            }
            changed();
        }
    }
}
