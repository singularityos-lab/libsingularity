namespace Singularity.Home {

    public enum DeviceKind {
        LIGHT,
        PLUG,
        THERMOSTAT,
        LOCK,
        CAMERA,
        COVER,
        SENSOR,
        SPEAKER,
        OTHER;

        public static DeviceKind parse(string id) {
            switch (id) {
                case "light": return LIGHT;
                case "plug": return PLUG;
                case "thermostat": return THERMOSTAT;
                case "lock": return LOCK;
                case "camera": return CAMERA;
                case "cover": return COVER;
                case "sensor": return SENSOR;
                case "speaker": return SPEAKER;
                default: return OTHER;
            }
        }

        public string icon_name() {
            switch (this) {
                case LIGHT: return "sinty-light-symbolic";
                case PLUG: return "sinty-plug-symbolic";
                case THERMOSTAT: return "sinty-thermostat-symbolic";
                case LOCK: return "changes-prevent-symbolic";
                case CAMERA: return "camera-web-symbolic";
                case COVER: return "sinty-blinds-symbolic";
                case SENSOR: return "sinty-sensor-symbolic";
                case SPEAKER: return "audio-speakers-symbolic";
                default: return "emblem-system-symbolic";
            }
        }

        public bool toggles() {
            return this == LIGHT || this == PLUG || this == LOCK || this == COVER || this == SPEAKER;
        }
    }

    public class Room : Object {
        public string id { get; construct; }
        public string name { get; construct; }

        public Room(string id, string name) {
            Object(id: id, name: name);
        }
    }

    public class Scene : Object {
        public string id { get; construct; }
        public string name { get; construct; }
        public string icon { get; construct; }

        public Scene(string id, string name, string icon) {
            Object(id: id, name: name, icon: icon);
        }
    }

    public class Device : Object {
        public string id { get; construct; }
        public string name { get; set; default = ""; }
        public string room { get; set; default = ""; }
        public DeviceKind kind { get; set; default = DeviceKind.OTHER; }
        public bool on { get; set; default = false; }
        public double level { get; set; default = -1; }
        public double temperature { get; set; }
        public double target { get; set; }
        public double humidity { get; set; }
        public string snapshot { get; set; default = ""; }
        public bool reachable { get; set; default = true; }

        public Device(string id) {
            Object(id: id);
        }

        construct {
            temperature = double.NAN;
            target = double.NAN;
            humidity = double.NAN;
        }

        public string state_label {
            owned get {
                if (!reachable) return _("Not responding");
                switch (kind) {
                    case DeviceKind.THERMOSTAT:
                        if (temperature.is_nan()) return "";
                        return target.is_nan() ? _("%.1f°").printf(temperature) : _("%.1f° · set to %.1f°").printf(temperature, target);
                    case DeviceKind.LOCK: return on ? _("Locked") : _("Unlocked");
                    case DeviceKind.COVER: return on ? _("Open") : _("Closed");
                    case DeviceKind.SENSOR:
                        if (!temperature.is_nan() && !humidity.is_nan()) return _("%.1f° · %d%%").printf(temperature, (int) humidity);
                        return temperature.is_nan() ? "" : _("%.1f°").printf(temperature);
                    case DeviceKind.CAMERA: return _("Live");
                    default:
                        if (!on) return _("Off");
                        return level > 0 ? _("%d%%").printf((int) Math.round(level * 100)) : _("On");
                }
            }
        }

        internal void apply(Variant attrs) {
            var iter = attrs.iterator();
            string key;
            Variant value;
            while (iter.next("{sv}", out key, out value)) {
                switch (key) {
                    case "on": if (value.is_of_type(VariantType.BOOLEAN)) on = value.get_boolean(); break;
                    case "level": if (value.is_of_type(VariantType.DOUBLE)) level = value.get_double(); break;
                    case "temperature": if (value.is_of_type(VariantType.DOUBLE)) temperature = value.get_double(); break;
                    case "target": if (value.is_of_type(VariantType.DOUBLE)) target = value.get_double(); break;
                    case "humidity": if (value.is_of_type(VariantType.DOUBLE)) humidity = value.get_double(); break;
                    case "snapshot": if (value.is_of_type(VariantType.STRING)) snapshot = value.get_string(); break;
                    case "reachable": if (value.is_of_type(VariantType.BOOLEAN)) reachable = value.get_boolean(); break;
                    default: break;
                }
            }
        }
    }

    public class Bridge : Object {
        public string id { get; construct; }
        public string kind { get; construct; }
        public string address { get; construct; }
        public string status { get; construct; }

        public Bridge(string id, string kind, string address, string status) {
            Object(id: id, kind: kind, address: address, status: status);
        }

        public bool connected {
            get { return status == "connected"; }
        }

        public string status_label {
            owned get {
                if (status == "connected") return _("Connected");
                if (status == "connecting") return _("Connecting");
                if (status == "rejected") return _("The access token was refused");
                if (status.has_prefix("offline")) return _("Not reachable");
                return status;
            }
        }
    }

    public class Hub : Object {
        public const string NAME = "dev.sinty.Home1";
        public const string PATH = "/dev/sinty/Home1";
        public const string IFACE = "dev.sinty.Home1";

        private static Hub? instance = null;
        private DBusConnection? bus = null;
        private string owner = "";
        private uint changed_id = 0;
        private uint doorbell_id = 0;

        public GenericArray<Room> rooms { get; private set; default = new GenericArray<Room>(); }
        public GenericArray<Device> devices { get; private set; default = new GenericArray<Device>(); }
        public GenericArray<Scene> scenes { get; private set; default = new GenericArray<Scene>(); }
        public bool available { get { return owner != ""; } }

        public signal void changed();
        public signal void doorbell(Device? camera, string snapshot);

        public static Hub get_default() {
            if (instance == null) instance = new Hub();
            return instance;
        }

        private Hub() {
            Bus.get.begin(BusType.SYSTEM, null, (obj, res) => {
                try {
                    bus = Bus.get.end(res);
                } catch (Error e) {
                    return;
                }
                Bus.watch_name_on_connection(bus, NAME, BusNameWatcherFlags.NONE,
                    (c, name, name_owner) => appeared(name_owner), () => vanished());
            });
        }

        public Device? device(string id) {
            foreach (var d in devices) {
                if (d.id == id) return d;
            }
            return null;
        }

        public GenericArray<Device> in_room(string room) {
            var list = new GenericArray<Device>();
            foreach (var d in devices) {
                if (d.room == room) list.add(d);
            }
            return list;
        }

        public Device? first_of(DeviceKind kind) {
            foreach (var d in devices) {
                if (d.kind == kind) return d;
            }
            return null;
        }

        public Device? door_for(Device? camera) {
            Device? fallback = null;
            foreach (var d in devices) {
                if (d.kind != DeviceKind.LOCK || !d.reachable) continue;
                if (camera != null && camera.room != "" && d.room == camera.room && d.on) return d;
                if (fallback == null && d.on) fallback = d;
            }
            return fallback;
        }

        public async void set_device(Device device, HashTable<string, Variant> attrs) throws Error {
            if (bus == null || owner == "") throw new IOError.NOT_CONNECTED(_("The home hub is not running"));
            var builder = new VariantBuilder(new VariantType("a{sv}"));
            attrs.foreach((k, v) => builder.add("{sv}", k, v));
            yield bus.call(NAME, PATH, IFACE, "SetDevice", new Variant("(sa{sv})", device.id, builder),
                null, DBusCallFlags.NONE, 10000);
        }

        public async void toggle(Device device) throws Error {
            var attrs = new HashTable<string, Variant>(str_hash, str_equal);
            attrs["on"] = new Variant.boolean(!device.on);
            yield set_device(device, attrs);
        }

        public async void activate_scene(Scene scene) throws Error {
            if (bus == null || owner == "") throw new IOError.NOT_CONNECTED(_("The home hub is not running"));
            yield bus.call(NAME, PATH, IFACE, "ActivateScene", new Variant("(s)", scene.id), null, DBusCallFlags.NONE, 10000);
        }

        private void ensure() throws Error {
            if (bus == null || owner == "") throw new IOError.NOT_CONNECTED(_("The home hub is not running"));
        }

        public async GenericArray<Bridge> list_bridges() throws Error {
            ensure();
            var reply = yield bus.call(NAME, PATH, IFACE, "ListBridges", null, new VariantType("(a(ssss))"), DBusCallFlags.NONE, 10000);
            var list = new GenericArray<Bridge>();
            var iter = reply.get_child_value(0).iterator();
            string id, kind, address, status;
            while (iter.next("(ssss)", out id, out kind, out address, out status)) list.add(new Bridge(id, kind, address, status));
            return list;
        }

        public async string add_bridge(string kind, string address, string token) throws Error {
            ensure();
            var reply = yield bus.call(NAME, PATH, IFACE, "AddBridge", new Variant("(sss)", kind, address, token),
                new VariantType("(s)"), DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 30000);
            return reply.get_child_value(0).get_string();
        }

        public async void remove_bridge(string id) throws Error {
            ensure();
            yield bus.call(NAME, PATH, IFACE, "RemoveBridge", new Variant("(s)", id), null, DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 30000);
        }

        public async void commission(string bridge, string code) throws Error {
            ensure();
            yield bus.call(NAME, PATH, IFACE, "Commission", new Variant("(ss)", bridge, code), null, DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 300000);
        }

        public async void move_device(Device device, string room) throws Error {
            var attrs = new HashTable<string, Variant>(str_hash, str_equal);
            attrs["room"] = new Variant.string(room);
            yield set_device(device, attrs);
        }

        private void appeared(string name_owner) {
            owner = name_owner;
            if (changed_id == 0) {
                changed_id = bus.signal_subscribe(null, IFACE, "Changed", PATH, null, DBusSignalFlags.NONE, (c, sender, p, i, m, args) => {
                    if (sender == owner) load.begin();
                });
                doorbell_id = bus.signal_subscribe(null, IFACE, "Doorbell", PATH, null, DBusSignalFlags.NONE, (c, sender, p, i, m, args) => {
                    if (sender != owner) return;
                    string id = args.get_child_value(0).get_string();
                    doorbell(id != "" ? device(id) : null, args.get_child_value(1).get_string());
                });
            }
            load.begin();
        }

        private void vanished() {
            owner = "";
            rooms = new GenericArray<Room>();
            devices = new GenericArray<Device>();
            scenes = new GenericArray<Scene>();
            changed();
        }

        private async void load() {
            Variant reply;
            try {
                reply = yield bus.call(NAME, PATH, IFACE, "GetState", null,
                    new VariantType("(a(ss)a(ssssa{sv})a(sss))"), DBusCallFlags.NONE, 10000);
            } catch (Error e) {
                return;
            }
            var next_rooms = new GenericArray<Room>();
            var room_iter = reply.get_child_value(0).iterator();
            string id, name, room, kind, icon;
            while (room_iter.next("(ss)", out id, out name)) next_rooms.add(new Room(id, name));
            var next_devices = new GenericArray<Device>();
            var dev_iter = reply.get_child_value(1).iterator();
            Variant attrs;
            while (dev_iter.next("(ssss@a{sv})", out id, out name, out room, out kind, out attrs)) {
                var d = device(id) ?? new Device(id);
                d.name = name;
                d.room = room;
                d.kind = DeviceKind.parse(kind);
                d.apply(attrs);
                next_devices.add(d);
            }
            var next_scenes = new GenericArray<Scene>();
            var scene_iter = reply.get_child_value(2).iterator();
            while (scene_iter.next("(sss)", out id, out name, out icon)) next_scenes.add(new Scene(id, name, icon));
            rooms = next_rooms;
            devices = next_devices;
            scenes = next_scenes;
            changed();
        }
    }
}
