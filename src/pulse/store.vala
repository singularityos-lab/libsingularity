namespace Singularity.Pulse {

    public class Sample : Object {
        public Point[] points;

        public Sample(Point[] points) {
            this.points = points;
        }
    }

    public class Gesture : Object {
        public string id { get; construct; }
        public string name { get; set; }
        public string action_kind { get; set; }
        public string action_target { get; set; }
        public string action_label { get; set; }
        public Gee.ArrayList<Sample> samples { get; default = new Gee.ArrayList<Sample>(); }

        public Gesture(string id, string name, string action_kind, string action_target, string action_label) {
            Object(id: id, name: name, action_kind: action_kind,
                   action_target: action_target, action_label: action_label);
        }
    }

    public class Store : Object {
        private static Store? instance = null;

        public string path { get; construct; }
        public Gee.ArrayList<Gesture> gestures { get; default = new Gee.ArrayList<Gesture>(); }

        public signal void changed();

        private DurableFile file;
        private FileMonitor? monitor = null;
        private string? last_written = null;

        public static Store get_default() {
            if (instance == null) {
                instance = new Store(Path.build_filename(
                    Environment.get_user_config_dir(), "singularity", "pulse", "gestures.json"));
            }
            return instance;
        }

        public Store(string path) {
            Object(path: path);
        }

        construct {
            file = new DurableFile(path, 0644);
            load();
            try {
                monitor = File.new_for_path(path).monitor_file(FileMonitorFlags.NONE);
                monitor.changed.connect((f, other, event) => {
                    if (event != FileMonitorEvent.CHANGES_DONE_HINT && event != FileMonitorEvent.CREATED
                        && event != FileMonitorEvent.DELETED) return;
                    reload_if_foreign();
                });
            } catch (Error e) {
                monitor = null;
            }
        }

        public Gesture? find(string id) {
            foreach (var g in gestures) {
                if (g.id == id) return g;
            }
            return null;
        }

        public Gesture? add(string name, string action_kind, string action_target,
                            string action_label, Point[] raw) {
            Point[]? points = Recognizer.normalize(raw);
            if (points == null) return null;
            var gesture = new Gesture(Uuid.string_random(), name, action_kind, action_target, action_label);
            gesture.samples.add(new Sample(points));
            gestures.add(gesture);
            save();
            return gesture;
        }

        public bool add_sample(string id, Point[] raw) {
            var gesture = find(id);
            Point[]? points = Recognizer.normalize(raw);
            if (gesture == null || points == null) return false;
            gesture.samples.add(new Sample(points));
            save();
            return true;
        }

        public bool replace_samples(string id, Point[] raw) {
            var gesture = find(id);
            Point[]? points = Recognizer.normalize(raw);
            if (gesture == null || points == null) return false;
            gesture.samples.clear();
            gesture.samples.add(new Sample(points));
            save();
            return true;
        }

        public void rename(string id, string name) {
            var gesture = find(id);
            string clean = name.strip();
            if (gesture == null || clean == "" || gesture.name == clean) return;
            gesture.name = clean;
            save();
        }

        public void set_action(string id, string kind, string target, string label) {
            var gesture = find(id);
            if (gesture == null) return;
            gesture.action_kind = kind;
            gesture.action_target = target;
            gesture.action_label = label;
            save();
        }

        public void remove(string id) {
            var gesture = find(id);
            if (gesture == null) return;
            gestures.remove(gesture);
            save();
        }

        public string serialize() {
            var builder = new Json.Builder();
            builder.begin_object();
            builder.set_member_name("version");
            builder.add_int_value(1);
            builder.set_member_name("gestures");
            builder.begin_array();
            foreach (var g in gestures) {
                builder.begin_object();
                builder.set_member_name("id");
                builder.add_string_value(g.id);
                builder.set_member_name("name");
                builder.add_string_value(g.name);
                builder.set_member_name("kind");
                builder.add_string_value(g.action_kind);
                builder.set_member_name("target");
                builder.add_string_value(g.action_target);
                builder.set_member_name("label");
                builder.add_string_value(g.action_label);
                builder.set_member_name("samples");
                builder.begin_array();
                foreach (var s in g.samples) {
                    builder.begin_array();
                    foreach (var p in s.points) {
                        builder.add_double_value(Math.round(p.x * 10000.0) / 10000.0);
                        builder.add_double_value(Math.round(p.y * 10000.0) / 10000.0);
                    }
                    builder.end_array();
                }
                builder.end_array();
                builder.end_object();
            }
            builder.end_array();
            builder.end_object();
            var generator = new Json.Generator();
            generator.set_root(builder.get_root());
            return generator.to_data(null);
        }

        public void parse(string data) {
            gestures.clear();
            var parser = new Json.Parser();
            try {
                parser.load_from_data(data);
            } catch (Error e) {
                return;
            }
            var root = parser.get_root();
            if (root == null || root.get_node_type() != Json.NodeType.OBJECT) return;
            var object = root.get_object();
            if (!object.has_member("gestures")) return;
            var list = object.get_array_member("gestures");
            if (list == null) return;
            list.foreach_element((array, index, node) => {
                if (node.get_node_type() != Json.NodeType.OBJECT) return;
                var item = node.get_object();
                string id = item.get_string_member_with_default("id", "");
                if (id == "") return;
                var gesture = new Gesture(id,
                    item.get_string_member_with_default("name", ""),
                    item.get_string_member_with_default("kind", ""),
                    item.get_string_member_with_default("target", ""),
                    item.get_string_member_with_default("label", ""));
                if (item.has_member("samples")) {
                    item.get_array_member("samples").foreach_element((a, i, sample_node) => {
                        if (sample_node.get_node_type() != Json.NodeType.ARRAY) return;
                        var values = sample_node.get_array();
                        if (values.get_length() != Recognizer.SAMPLES * 2) return;
                        Point[] points = {};
                        for (uint k = 0; k < values.get_length(); k += 2) {
                            points += Point(values.get_double_element(k), values.get_double_element(k + 1));
                        }
                        gesture.samples.add(new Sample(points));
                    });
                }
                if (gesture.samples.size > 0) gestures.add(gesture);
            });
        }

        private void load() {
            string data;
            try {
                FileUtils.get_contents(path, out data);
            } catch (Error e) {
                gestures.clear();
                return;
            }
            last_written = data;
            parse(data);
        }

        private void reload_if_foreign() {
            string data;
            try {
                FileUtils.get_contents(path, out data);
            } catch (Error e) {
                data = "";
            }
            if (data == last_written) return;
            last_written = data;
            parse(data);
            changed();
        }

        private void save() {
            DirUtils.create_with_parents(Path.get_dirname(path), 0700);
            string data = serialize();
            last_written = data;
            file.write(data);
            changed();
        }
    }
}
