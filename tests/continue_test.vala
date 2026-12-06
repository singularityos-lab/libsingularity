[DBus (name = "dev.sinty.Nearby1")]
class FakeNearby : Object {
    public string[] moved = {};

    public HashTable<string, Variant>[] list_devices() throws DBusError, IOError {
        return { device("laptop", true, true, false), device("phone", true, false, true), device("tv", false, true, true), device("watch", true, false, false) };
    }

    public string move_app(string id, string app_id) throws DBusError, IOError {
        moved += id + " " + app_id;
        return "t%d".printf(moved.length);
    }

    private static HashTable<string, Variant> device(string id, bool reachable, bool moves, bool shows) {
        var d = new HashTable<string, Variant>(str_hash, str_equal);
        d["id"] = id;
        d["name"] = id;
        d["paired"] = true;
        d["reachable"] = reachable;
        d["can-move-apps"] = moves;
        d["can-show-apps"] = shows;
        return d;
    }
}

int main() {
    var loop = new MainLoop();
    var fake = new FakeNearby();
    var bus = Bus.get_sync(BusType.SESSION);
    bus.register_object("/dev/sinty/Nearby", fake);
    Bus.own_name_on_connection(bus, "dev.sinty.Nearby", BusNameOwnerFlags.NONE, () => {
        var client = Singularity.NearbyClient.get_default();
        client.refresh.begin((o, r) => {
            client.refresh.end(r);
            string[] ids = {};
            foreach (var d in client.app_targets()) ids += d.id;
            assert(string.joinv(",", ids) == "laptop,phone");
            client.move_apps.begin("laptop", { "dev.sinty.Edit", "dev.sinty.Music" }, (o2, r2) => {
                client.move_apps.end(r2);
                assert(string.joinv(";", fake.moved) == "laptop dev.sinty.Edit;laptop dev.sinty.Music");
                print("continue ok\n");
                loop.quit();
            });
        });
    }, () => {});
    Timeout.add_seconds(20, () => { assert_not_reached(); });
    loop.run();
    return 0;
}
