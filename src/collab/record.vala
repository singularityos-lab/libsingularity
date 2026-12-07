namespace Singularity.Collab {

    public class Record : Shared {
        private Gee.LinkedList<string> order = new Gee.LinkedList<string>();
        private Gee.HashMap<string, Shared> parts = new Gee.HashMap<string, Shared>();

        public Record() {
            Object();
            before_remote.connect(() => {
                foreach (var p in parts.values) p.before_remote();
            });
            after_remote.connect(() => {
                foreach (var p in parts.values) p.after_remote();
            });
        }

        public void add(string name, Shared part) {
            if (parts.has_key(name)) return;
            part.owner = this;
            part.part_name = name;
            parts[name] = part;
            order.add(name);
        }

        public Shared? part(string name) {
            return parts[name];
        }

        public Text? text(string name) {
            return parts[name] as Text;
        }

        public Document? document(string name) {
            return parts[name] as Document;
        }

        public Gee.List<string> names() {
            return order.read_only_view;
        }

        internal void queue_part(string name, Json.Node op) {
            var o = new Json.Object();
            o.set_string_member("n", name);
            o.set_member("o", op);
            var node = new Json.Node(Json.NodeType.OBJECT);
            node.set_object(o);
            queue(node);
        }

        protected override void apply(Json.Node node, string author) {
            if (node.get_node_type() != Json.NodeType.OBJECT) return;
            var o = node.get_object();
            var p = parts[o.get_string_member_with_default("n", "")];
            var op = o.get_member("o");
            if (p == null || op == null) return;
            p.apply_op(op, author);
        }

        public string snapshot() {
            var o = new Json.Object();
            foreach (string name in order) o.set_string_member(name, Session.snapshot_of(parts[name]));
            return encode(o);
        }

        public void load(string snapshot) {
            var o = decode(snapshot);
            if (o == null) return;
            foreach (string name in order) {
                if (!o.has_member(name)) continue;
                string s = o.get_string_member_with_default(name, "");
                var p = parts[name];
                if (p is Text) ((Text) p).load(s);
                else if (p is Document) ((Document) p).load(s);
                else if (p is Record) ((Record) p).load(s);
            }
        }
    }
}
