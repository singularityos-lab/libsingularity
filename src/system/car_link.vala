namespace Singularity.Car {

    public class Radio : Object {
        public string fingerprint { get; construct; }
        public string name { get; construct; }
        public string added { get; construct; }

        public Radio(string fingerprint, string name, string added) {
            Object(fingerprint: fingerprint, name: name, added: added);
        }
    }

    public class Access : Object {
        public string address { get; construct; }
        public string name { get; construct; }
        public string contacts { get; construct; }
        public string messages { get; construct; }

        public Access(string address, string name, string contacts, string messages) {
            Object(address: address, name: name, contacts: contacts, messages: messages);
        }
    }

    public class Link : Object {
        private const string AUTO_NAME = "dev.sinty.Auto1";
        private const string AUTO_PATH = "/dev/sinty/Auto1";
        private const string KIT_NAME = "dev.sinty.Auto.Car";
        private const string KIT_PATH = "/dev/sinty/Auto/Car";
        private const string KIT_IFACE = "dev.sinty.Auto.Car1";

        private static Link? instance;
        private DBusConnection? bus;

        public bool available { get; private set; default = false; }
        public bool kit_available { get; private set; default = false; }
        public bool connected { get; private set; default = false; }
        public string head_unit { get; private set; default = ""; }
        public string pairing_code { get; private set; default = ""; }
        public string pairing_name { get; private set; default = ""; }
        public string identity { get; private set; default = ""; }
        public string identity_name { get; private set; default = ""; }
        public string identity_ends { get; private set; default = ""; }
        public string trust_mode { get; private set; default = "open"; }
        public string last_refusal { get; private set; default = ""; }

        public signal void changed();
        public signal void pairing_requested(string code, string name);
        public signal void access_requested(string address, string name, string kind);

        public static Link get_default() {
            if (instance == null) instance = new Link();
            return instance;
        }

        construct {
            Bus.get.begin(BusType.SESSION, null, (obj, res) => {
                try {
                    bus = Bus.get.end(res);
                } catch (Error e) {
                    return;
                }
                bus.signal_subscribe(AUTO_NAME, "org.freedesktop.DBus.Properties", "PropertiesChanged", AUTO_PATH, null, DBusSignalFlags.NONE,
                    (c, sender, path, iface, name, args) => {
                        Variant props;
                        args.get_child(1, "@a{sv}", out props);
                        apply(props);
                    });
                bus.signal_subscribe(AUTO_NAME, AUTO_NAME, "PairedChanged", AUTO_PATH, null, DBusSignalFlags.NONE, (c, s, p, i, n, a) => changed());
                bus.signal_subscribe(KIT_NAME, KIT_IFACE, null, KIT_PATH, null, DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
                    if (name == "AccessRequested") {
                        string address, who, kind;
                        args.get("(sss)", out address, out who, out kind);
                        access_requested(address, who, kind);
                    }
                    changed();
                });
                Bus.watch_name_on_connection(bus, AUTO_NAME, BusNameWatcherFlags.NONE,
                    (c, n, owner) => { available = true; load.begin(); },
                    (c, n) => { available = false; connected = false; pairing_code = ""; changed(); });
                Bus.watch_name_on_connection(bus, KIT_NAME, BusNameWatcherFlags.NONE,
                    (c, n, owner) => { kit_available = true; changed(); },
                    (c, n) => { kit_available = false; changed(); });
            });
        }

        private async void load() {
            try {
                var reply = yield bus.call(AUTO_NAME, AUTO_PATH, "org.freedesktop.DBus.Properties", "GetAll",
                    new Variant("(s)", AUTO_NAME), new VariantType("(a{sv})"), DBusCallFlags.NONE, 5000);
                apply(reply.get_child_value(0));
            } catch (Error e) {
                changed();
            }
        }

        private static string text(Variant props, string key, string fallback) {
            var v = props.lookup_value(key, VariantType.STRING);
            return v != null ? v.get_string() : fallback;
        }

        private void apply(Variant props) {
            var on = props.lookup_value("Connected", VariantType.BOOLEAN);
            if (on != null) connected = on.get_boolean();
            head_unit = text(props, "HeadUnit", head_unit);
            identity = text(props, "Identity", identity);
            identity_name = text(props, "IdentityName", identity_name);
            identity_ends = text(props, "IdentityEnds", identity_ends);
            trust_mode = text(props, "TrustMode", trust_mode);
            last_refusal = text(props, "LastRefusal", last_refusal);
            pairing_name = text(props, "PairingName", pairing_name);
            string before = pairing_code;
            pairing_code = text(props, "PairingCode", pairing_code);
            if (pairing_code != "" && pairing_code != before) pairing_requested(pairing_code, pairing_name);
            changed();
        }

        private async Variant? call(string name, string path, string iface, string method, Variant? args, string? reply) throws Error {
            if (bus == null) throw new IOError.NOT_CONNECTED("the session bus is not available");
            return yield bus.call(name, path, iface, method, args, reply != null ? new VariantType(reply) : null, DBusCallFlags.NONE, 10000);
        }

        public async bool confirm_pairing(string code) throws Error {
            var reply = yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "ConfirmPairing", new Variant("(s)", code), "(b)");
            return reply.get_child_value(0).get_boolean();
        }

        public async void reject_pairing() throws Error {
            yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "RejectPairing", null, null);
        }

        public async GenericArray<Radio> radios() throws Error {
            var list = new GenericArray<Radio>();
            var reply = yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "Paired", null, "(aas)");
            var rows = reply.get_child_value(0);
            for (size_t i = 0; i < rows.n_children(); i++) {
                string[] row = rows.get_child_value(i).get_strv();
                if (row.length >= 3) list.add(new Radio(row[0], row[1], row[2]));
            }
            return list;
        }

        public async void forget_radio(string fingerprint) throws Error {
            yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "Forget", new Variant("(s)", fingerprint), null);
        }

        public async void import_certificate(string certificate, string key) throws Error {
            yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "ImportCertificate", new Variant("(ss)", certificate, key), null);
        }

        public async void remove_certificate() throws Error {
            yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "RemoveCertificate", null, null);
        }

        public async void use_trust_mode(string mode) throws Error {
            yield call(AUTO_NAME, AUTO_PATH, AUTO_NAME, "SetTrustMode", new Variant("(s)", mode), null);
        }

        public async GenericArray<Access> cars() throws Error {
            var list = new GenericArray<Access>();
            var reply = yield call(KIT_NAME, KIT_PATH, KIT_IFACE, "List", null, "(a(ssss))");
            var rows = reply.get_child_value(0);
            for (size_t i = 0; i < rows.n_children(); i++) {
                string address, name, contacts, messages;
                rows.get_child_value(i).get("(ssss)", out address, out name, out contacts, out messages);
                list.add(new Access(address, name, contacts, messages));
            }
            return list;
        }

        public async void set_access(string address, string kind, string state) throws Error {
            yield call(KIT_NAME, KIT_PATH, KIT_IFACE, "SetAccess", new Variant("(sss)", address, kind, state), null);
        }

        public async void forget_car(string address) throws Error {
            yield call(KIT_NAME, KIT_PATH, KIT_IFACE, "Forget", new Variant("(s)", address), null);
        }
    }
}
