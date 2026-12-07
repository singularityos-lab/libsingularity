namespace Singularity.Collab {

    public delegate string TextGetter();
    public delegate void TextSetter(string text, string author);
    public delegate Gee.Map<string, string> UnitsGetter();
    public delegate void UnitsSetter(Gee.Map<string, string?> changed, string author);

    public class TextBinding : Object {
        public Text text { get; private set; }
        private TextGetter getter;
        private TextSetter setter;
        private string last;
        private bool applying = false;
        private bool dirty = false;
        private string pending_author = "";

        public TextBinding(Text text, owned TextGetter getter, owned TextSetter setter) {
            this.text = text;
            this.getter = (owned) getter;
            this.setter = (owned) setter;
            last = text.to_string();
            text.before_remote.connect(local_changed);
            text.inserted.connect((o, s, author) => remote(author));
            text.removed.connect((o, n, author) => remote(author));
            text.after_remote.connect(apply_remote);
        }

        public static void diff(string before, string after, out int start, out int removed, out string inserted) {
            int a_len = before.char_count();
            int b_len = after.char_count();
            int prefix = 0;
            int ia = 0, ib = 0;
            unichar ca, cb;
            while (prefix < a_len && prefix < b_len) {
                int na = ia, nb = ib;
                before.get_next_char(ref na, out ca);
                after.get_next_char(ref nb, out cb);
                if (ca != cb) break;
                ia = na;
                ib = nb;
                prefix++;
            }
            int suffix = 0;
            int ea = before.length, eb = after.length;
            while (suffix < a_len - prefix && suffix < b_len - prefix) {
                int pa = ea, pb = eb;
                before.get_prev_char(ref pa, out ca);
                after.get_prev_char(ref pb, out cb);
                if (ca != cb) break;
                ea = pa;
                eb = pb;
                suffix++;
            }
            start = prefix;
            removed = a_len - prefix - suffix;
            inserted = after.substring(ib, (long) (eb - ib));
        }

        public void local_changed() {
            if (applying) return;
            string now = getter();
            if (now == last) return;
            int start, removed;
            string inserted;
            diff(last, now, out start, out removed, out inserted);
            if (removed > 0) text.delete(start, removed);
            if (inserted != "") text.insert(start, inserted);
            last = now;
        }

        private void remote(string author) {
            pending_author = author;
            dirty = true;
        }

        private void apply_remote() {
            if (!dirty) return;
            dirty = false;
            last = text.to_string();
            applying = true;
            setter(last, pending_author);
            applying = false;
        }
    }

    public class UnitsBinding : Object {
        public Document document { get; private set; }
        private UnitsGetter getter;
        private UnitsSetter setter;
        private Gee.HashMap<string, string?> incoming = new Gee.HashMap<string, string?>();
        private string pending_author = "";
        private bool applying = false;

        public UnitsBinding(Document document, owned UnitsGetter getter, owned UnitsSetter setter) {
            this.document = document;
            this.getter = (owned) getter;
            this.setter = (owned) setter;
            document.before_remote.connect(local_changed);
            document.changed.connect((key, value, author) => {
                incoming[key] = value;
                pending_author = author;
            });
            document.after_remote.connect(apply_remote);
        }

        private void apply_remote() {
            if (incoming.size == 0) return;
            var batch = incoming;
            incoming = new Gee.HashMap<string, string?>();
            applying = true;
            setter(batch, pending_author);
            applying = false;
            adopt_local(batch.keys);
        }

        public void local_changed() {
            if (applying) return;
            document.update(getter());
        }

        public void adopt_local(Gee.Collection<string>? keys = null) {
            var local = getter();
            if (keys == null) {
                foreach (var e in local.entries) document.adopt(e.key, e.value);
                return;
            }
            foreach (string k in keys) {
                if (local.has_key(k)) document.adopt(k, local[k]);
            }
        }
    }

    public class Session : Object {
        public Shared model { get; construct; }
        public string kind { get; construct; }
        public string title { get; set; }
        public string id { get; private set; default = ""; }
        public bool hosting { get; private set; default = false; }
        public Gee.ArrayList<string> people { get; default = new Gee.ArrayList<string>(); }

        public signal void person_joined(string name);
        public signal void person_left(string name);
        public signal void closed();

        private ulong joined_id = 0;
        private ulong left_id = 0;
        private ulong ended_id = 0;
        private ulong presence_id = 0;
        private ulong agent_joined_id = 0;
        private ulong agent_left_id = 0;
        private string own_agent = "";
        private Gee.HashMap<string, string> agents = new Gee.HashMap<string, string>();

        public Session(string kind, string title, Shared model) {
            Object(kind: kind, title: title, model: model);
        }

        public bool active {
            get { return id != ""; }
        }

        internal static string snapshot_of(Shared model) {
            if (model is Text) return ((Text) model).snapshot();
            if (model is Document) return ((Document) model).snapshot();
            if (model is Record) return ((Record) model).snapshot();
            return "";
        }

        private void wire(string session_id) {
            id = session_id;
            model.attach(session_id);
            var client = Client.get_default();
            joined_id = client.joined.connect((sid, name) => {
                if (sid != id) return;
                if (!people.contains(name)) people.add(name);
                person_joined(name);
                if (own_agent != "") tell_agent(true);
            });
            left_id = client.left.connect((sid, name) => {
                if (sid != id) return;
                people.remove(name);
                person_left(name);
                var gone = new Gee.ArrayList<string>();
                foreach (var e in agents.entries) if (e.value == name) gone.add(e.key);
                foreach (string agent in gone) agent_gone(agent);
            });
            presence_id = model.presence.connect(read_agent);
            var agent = AgentPresence.get_default();
            agent.claim();
            agent_joined_id = agent.joined.connect(() => agent_here(true));
            agent_left_id = agent.left.connect(() => agent_here(false));
            if (agent.active) agent_here(true);
            ended_id = client.ended.connect((sid) => {
                if (sid != id) return;
                finish();
            });
        }

        private static string owner_name() {
            string real = Environment.get_real_name();
            return real != "" && real != "Unknown" ? real : Environment.get_user_name();
        }

        private void tell_agent(bool here) {
            var state = new Json.Object();
            var agent = new Json.Object();
            agent.set_string_member("name", AgentPresence.get_default().owned_name(owner_name()));
            agent.set_string_member("owner", owner_name());
            agent.set_boolean_member("here", here);
            state.set_object_member("agent", agent);
            model.set_presence(state);
        }

        private void agent_here(bool here) {
            if (here) {
                own_agent = AgentPresence.get_default().owned_name(owner_name());
                if (!people.contains(own_agent)) {
                    people.add(own_agent);
                    person_joined(own_agent);
                }
            } else if (own_agent != "") {
                people.remove(own_agent);
                person_left(own_agent);
                own_agent = "";
            }
            tell_agent(here);
        }

        private void read_agent(string author, Json.Object state) {
            if (!state.has_member("agent")) return;
            var agent = state.get_object_member("agent");
            if (agent == null || !agent.has_member("name")) return;
            string name = agent.get_string_member("name");
            if (name == own_agent) return;
            bool here = agent.has_member("here") && agent.get_boolean_member("here");
            if (!here) {
                agent_gone(name);
                return;
            }
            if (agents.has_key(name)) return;
            agents[name] = agent.has_member("owner") ? agent.get_string_member("owner") : "";
            people.add(name);
            person_joined(name);
        }

        private void agent_gone(string name) {
            if (!agents.has_key(name)) return;
            agents.unset(name);
            people.remove(name);
            person_left(name);
        }

        private void finish() {
            var agent = AgentPresence.get_default();
            if (agent_joined_id != 0) {
                if (own_agent != "") agent_here(false);
                agent.disconnect(agent_joined_id);
                agent.disconnect(agent_left_id);
                agent_joined_id = agent_left_id = 0;
                agent.release();
            }
            if (presence_id != 0) model.disconnect(presence_id);
            presence_id = 0;
            agents.clear();
            var client = Client.get_default();
            if (joined_id != 0) client.disconnect(joined_id);
            if (left_id != 0) client.disconnect(left_id);
            if (ended_id != 0) client.disconnect(ended_id);
            joined_id = left_id = ended_id = 0;
            model.flush();
            model.detach();
            id = "";
            closed();
        }

        public async void share_with(Person person, bool read_only = false) throws Error {
            var client = Client.get_default();
            if (id == "") {
                string sid = yield client.share(person.id, kind, title, snapshot_of(model), read_only);
                hosting = true;
                wire(sid);
            } else {
                yield client.invite(id, person.id);
            }
        }

        public void join(string session_id, string host_name) {
            hosting = false;
            people.add(host_name);
            wire(session_id);
        }

        public async bool resume(string session_id, bool as_host, string host_name) {
            string snapshot;
            var ops = yield Client.get_default().replay(session_id, out snapshot);
            if (ops == null) return false;
            hosting = as_host;
            if (!as_host && !people.contains(host_name)) people.add(host_name);
            wire(session_id);
            foreach (string op in ops) model.merge("", op);
            return true;
        }

        public async string create_link(bool read_only = false) throws Error {
            var client = Client.get_default();
            if (id == "") {
                string sid = yield client.share("", kind, title, snapshot_of(model), read_only);
                hosting = true;
                wire(sid);
            }
            return yield client.create_link(id);
        }

        public void share_link(Gtk.Widget anchor, bool read_only = false) {
            create_link.begin(read_only, (obj, res) => {
                try {
                    Client.show_link(anchor, create_link.end(res));
                } catch (Error e) {
                    warning("collab: %s", e.message);
                }
            });
        }

        public void pick_and_share(Gtk.Widget anchor, owned PersonPicked? shared = null) {
            var done = (owned) shared;
            Client.pick(anchor, true, (person) => {
                share_with.begin(person, false, (obj, res) => {
                    try {
                        share_with.end(res);
                        if (done != null) done(person);
                    } catch (Error e) {
                        warning("collab: %s", e.message);
                    }
                });
            }, () => share_link(anchor));
        }

        public async void stop() {
            if (id == "") return;
            model.flush();
            try {
                yield Client.get_default().leave(id);
            } catch (Error e) {
                debug("collab: %s", e.message);
            }
            if (id != "") finish();
        }

        public async void refresh_snapshot() {
            if (id == "" || !hosting) return;
            yield Client.get_default().update_snapshot(id, snapshot_of(model));
        }
    }

    public delegate void Sent(Person person);

    public static void send_to(Gtk.Widget anchor, string kind, string title, string payload, string text, owned Sent? sent = null) {
        var done = (owned) sent;
        Client.pick(anchor, false, (person) => {
            Client.get_default().send.begin(person.id, kind, title, payload, text, (obj, res) => {
                try {
                    Client.get_default().send.end(res);
                    if (done != null) done(person);
                } catch (Error e) {
                    warning("collab: %s", e.message);
                }
            });
        });
    }
}
