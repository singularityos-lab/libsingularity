using GLib;

namespace Singularity.Privacy {

    public enum LeaseKind {
        ONCE,
        HOUR,
        WHILE_OPEN,
        ALWAYS;

        public string to_id() {
            switch (this) {
                case ONCE: return "once";
                case HOUR: return "hour";
                case WHILE_OPEN: return "open";
                default: return "always";
            }
        }

        public static LeaseKind from_id(string id) {
            switch (id) {
                case "once": return ONCE;
                case "hour": return HOUR;
                case "open": return WHILE_OPEN;
                default: return ALWAYS;
            }
        }

        public string label() {
            switch (this) {
                case ONCE: return _("Only This Time");
                case HOUR: return _("For One Hour");
                case WHILE_OPEN: return _("While the App Is Open");
                default: return _("Always");
            }
        }
    }

    public class Lease : Object {
        public string app_id { get; set; default = ""; }
        public string category { get; set; default = ""; }
        public LeaseKind kind { get; set; default = LeaseKind.ALWAYS; }
        public int64 granted { get; set; default = 0; }
        public int64 until { get; set; default = 0; }
        public bool used { get; set; default = false; }

        public string detail() {
            switch (kind) {
                case LeaseKind.ONCE: return _("Allowed only this time");
                case LeaseKind.WHILE_OPEN: return _("Allowed while the app is open");
                case LeaseKind.HOUR:
                    var end = new DateTime.from_unix_local(until / TimeSpan.SECOND);
                    return _("Allowed until %s").printf(end.format("%H:%M"));
                default: return _("Allowed");
            }
        }
    }

    public class Leases : Object {
        public static string path() {
            return Path.build_filename(Environment.get_user_state_dir(), "singularity", "privacy-leases.json");
        }

        public static string? category_for(string table, string id) {
            if (table == PermissionStore.TABLE_DEVICES && (id == "camera" || id == "microphone")) return id;
            if (table == PermissionStore.TABLE_LOCATION) return "location";
            return null;
        }

        public static bool table_for(string category, out string table, out string id) {
            table = "";
            id = "";
            switch (category) {
                case "camera":
                case "microphone":
                    table = PermissionStore.TABLE_DEVICES;
                    id = category;
                    return true;
                case "location":
                    table = PermissionStore.TABLE_LOCATION;
                    id = "location";
                    return true;
                default:
                    return false;
            }
        }

        public static Gee.ArrayList<Lease> load() {
            var list = new Gee.ArrayList<Lease>();
            try {
                string text;
                if (!FileUtils.get_contents(path(), out text)) return list;
                var node = Json.from_string(text);
                if (node == null || node.get_node_type() != Json.NodeType.ARRAY) return list;
                foreach (var item in node.get_array().get_elements()) {
                    var o = item.get_object();
                    if (o == null) continue;
                    var lease = new Lease();
                    lease.app_id = o.get_string_member_with_default("app", "");
                    lease.category = o.get_string_member_with_default("category", "");
                    lease.kind = LeaseKind.from_id(o.get_string_member_with_default("kind", ""));
                    lease.granted = o.get_int_member_with_default("granted", 0);
                    lease.until = o.get_int_member_with_default("until", 0);
                    lease.used = o.get_boolean_member_with_default("used", false);
                    if (lease.app_id != "" && lease.category != "" && lease.kind != LeaseKind.ALWAYS) list.add(lease);
                }
            } catch (Error e) {
                debug("privacy leases: %s", e.message);
            }
            return list;
        }

        public static void save(Gee.List<Lease> leases) {
            var b = new Json.Builder();
            b.begin_array();
            foreach (var lease in leases) {
                b.begin_object();
                b.set_member_name("app").add_string_value(lease.app_id);
                b.set_member_name("category").add_string_value(lease.category);
                b.set_member_name("kind").add_string_value(lease.kind.to_id());
                b.set_member_name("granted").add_int_value(lease.granted);
                b.set_member_name("until").add_int_value(lease.until);
                b.set_member_name("used").add_boolean_value(lease.used);
                b.end_object();
            }
            b.end_array();
            try {
                DirUtils.create_with_parents(Path.get_dirname(path()), 0700);
                FileUtils.set_contents(path(), Json.to_string(b.get_root(), true));
            } catch (Error e) {
                warning("privacy leases: %s", e.message);
            }
        }

        public static void grant(string app_id, string category, LeaseKind kind) {
            var list = load();
            var kept = new Gee.ArrayList<Lease>();
            foreach (var l in list) {
                if (l.app_id != app_id || l.category != category) kept.add(l);
            }
            if (kind != LeaseKind.ALWAYS) {
                var lease = new Lease();
                lease.app_id = app_id;
                lease.category = category;
                lease.kind = kind;
                lease.granted = get_real_time();
                lease.until = kind == LeaseKind.HOUR ? lease.granted + TimeSpan.HOUR : 0;
                kept.add(lease);
            }
            save(kept);
        }
    }
}
