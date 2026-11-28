namespace Singularity {

    public class NavigationStatus : Object {
        public const string NAME = "dev.sinty.Navigation1";
        public const string PATH = "/dev/sinty/Navigation1";
        public const string IFACE = "dev.sinty.Navigation1";

        private static NavigationStatus? instance = null;
        private DBusConnection? bus = null;
        private uint watch_id = 0;
        private uint changed_id = 0;
        private string owner = "";

        public bool active { get; private set; default = false; }
        public string maneuver { get; private set; default = ""; }
        public double maneuver_distance { get; private set; default = 0; }
        public string instruction { get; private set; default = ""; }
        public string street { get; private set; default = ""; }
        public string destination { get; private set; default = ""; }
        public double remaining_distance { get; private set; default = 0; }
        public int64 arrival { get; private set; default = 0; }
        public string app_id { get; private set; default = ""; }

        public signal void changed();

        public static NavigationStatus get_default() {
            if (instance == null) instance = new NavigationStatus();
            return instance;
        }

        private NavigationStatus() {
            Bus.get.begin(BusType.SESSION, null, (obj, res) => {
                try {
                    bus = Bus.get.end(res);
                } catch (Error e) {
                    return;
                }
                watch_id = Bus.watch_name_on_connection(bus, NAME, BusNameWatcherFlags.NONE,
                    (c, name, name_owner) => appeared(name_owner), () => vanished());
            });
        }

        public string maneuver_icon {
            owned get {
                switch (maneuver) {
                    case "turn-left": return "go-previous-symbolic";
                    case "turn-right": return "go-next-symbolic";
                    case "arrive": return "mark-location-symbolic";
                    case "roundabout": return "view-refresh-symbolic";
                    case "u-turn": return "edit-undo-symbolic";
                    default: return "go-up-symbolic";
                }
            }
        }

        public static string format_distance(double meters) {
            if (meters < 1000) return _("%d m").printf((int) (Math.round(meters / 10) * 10));
            return _("%.1f km").printf(meters / 1000);
        }

        public string arrival_label {
            owned get {
                if (arrival <= 0) return "";
                return new DateTime.from_unix_local(arrival).format("%H:%M");
            }
        }

        private void appeared(string name_owner) {
            owner = name_owner;
            if (changed_id == 0) {
                changed_id = bus.signal_subscribe(null, "org.freedesktop.DBus.Properties", "PropertiesChanged", PATH, IFACE,
                    DBusSignalFlags.NONE, (c, sender, p, i, m, args) => {
                        if (sender == owner) apply(args.get_child_value(1));
                    });
            }
            bus.call.begin(NAME, PATH, "org.freedesktop.DBus.Properties", "GetAll", new Variant("(s)", IFACE),
                new VariantType("(a{sv})"), DBusCallFlags.NONE, -1, null, (obj, res) => {
                    try {
                        apply(bus.call.end(res).get_child_value(0));
                    } catch (Error e) {
                    }
                });
        }

        private void vanished() {
            owner = "";
            active = false;
            changed();
        }

        private void apply(Variant props) {
            var iter = props.iterator();
            string key;
            Variant value;
            while (iter.next("{sv}", out key, out value)) {
                switch (key) {
                    case "Active": if (value.is_of_type(VariantType.BOOLEAN)) active = value.get_boolean(); break;
                    case "Maneuver": if (value.is_of_type(VariantType.STRING)) maneuver = value.get_string(); break;
                    case "ManeuverDistance": if (value.is_of_type(VariantType.DOUBLE)) maneuver_distance = value.get_double(); break;
                    case "Instruction": if (value.is_of_type(VariantType.STRING)) instruction = value.get_string(); break;
                    case "Street": if (value.is_of_type(VariantType.STRING)) street = value.get_string(); break;
                    case "Destination": if (value.is_of_type(VariantType.STRING)) destination = value.get_string(); break;
                    case "RemainingDistance": if (value.is_of_type(VariantType.DOUBLE)) remaining_distance = value.get_double(); break;
                    case "Arrival": if (value.is_of_type(VariantType.INT64)) arrival = value.get_int64(); break;
                    case "AppId": if (value.is_of_type(VariantType.STRING)) app_id = value.get_string(); break;
                    default: break;
                }
            }
            changed();
        }
    }
}
