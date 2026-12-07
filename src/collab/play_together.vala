namespace Singularity.Collab {

    public class PlayTogether : Object {
        public const int64 DRIFT_MS = 1200;

        public Session session { get; private set; }
        public bool hosting { get; private set; }
        public bool read_only { get; private set; default = false; }
        public string media_title { get; private set; default = ""; }
        private Record record;
        private Document media;
        private Document state;
        private FileShare files;
        private ulong raw_id = 0;

        public signal void remote_state(bool playing, int64 position_ms, double rate, string author);
        public signal void media_changed();
        public signal void ended();

        public PlayTogether(string kind, string title, bool hosting) {
            this.hosting = hosting;
            record = new Record();
            media = new Document();
            state = new Document();
            record.add("media", media);
            record.add("state", state);
            session = new Session(kind, title, record);
            files = new FileShare((data) => {
                if (session.id != "") Client.get_default().whisper(session.id, data);
            });
            raw_id = Client.get_default().raw.connect((sid, author, data) => {
                if (sid == session.id) files.handle(author, data);
            });
            media.changed.connect((key, value, author) => {
                media_title = media.get("title") ?? "";
                if (key == "v") media_changed();
            });
            state.changed.connect((key, value, author) => {
                if (key == "s") emit_state(author);
            });
            session.closed.connect(() => {
                close();
                ended();
            });
        }

        public static bool is_remote_uri(string uri) {
            return uri.has_prefix("http://") || uri.has_prefix("https://");
        }

        public void set_media(string uri, string title) throws Error {
            media_title = title;
            if (is_remote_uri(uri)) {
                media.set("uri", uri);
                media.set("name", null);
            } else {
                var file = File.new_for_uri(uri);
                if (file.get_path() == null) throw new IOError.NOT_SUPPORTED(_("This media cannot be shared"));
                string name = file.get_basename();
                if (!FileShare.valid_path(name)) name = "media";
                files.serve_file(file, name);
                media.set("uri", null);
                media.set("name", name);
            }
            media.set("title", title);
            int v = int.parse(media.get("v") ?? "0") + 1;
            media.set("v", v.to_string());
        }

        public void join(string session_id, string snapshot, string role, string from) {
            read_only = role == "view";
            record.load(snapshot);
            media_title = media.get("title") ?? "";
            session.join(session_id, from);
        }

        public bool has_media {
            get { return media.get("uri") != null || media.get("name") != null; }
        }

        public async string fetch_media(Cancellable? cancellable = null) throws Error {
            string? uri = media.get("uri");
            if (uri != null) {
                if (!is_remote_uri(uri)) throw new IOError.INVALID_DATA(_("The shared media has an invalid address"));
                return uri;
            }
            string? name = media.get("name");
            if (name == null || !FileShare.valid_path(name) || name.contains("/")) throw new IOError.NOT_FOUND(_("Nothing is playing"));
            string dir = Path.build_filename(Environment.get_user_cache_dir(), "singularity", "play-together", session.id);
            DirUtils.create_with_parents(dir, 0700);
            var target = File.new_for_path(Path.build_filename(dir, name));
            var part = File.new_for_path(Path.build_filename(dir, "." + name + ".part"));
            yield files.fetch(name, part, cancellable);
            part.move(target, FileCopyFlags.OVERWRITE);
            return target.get_uri();
        }

        public void report(bool playing, int64 position_ms, double rate = 1.0) {
            if (read_only && !hosting) return;
            bool shared_playing;
            int64 shared_position;
            double shared_rate;
            if (current(out shared_playing, out shared_position, out shared_rate) && shared_playing == playing && shared_rate == rate && !needs_seek(position_ms, shared_position)) return;
            var o = new Json.Object();
            o.set_boolean_member("p", playing);
            o.set_int_member("pos", position_ms);
            o.set_int_member("t", get_real_time() / 1000);
            o.set_double_member("r", rate);
            state.set("s", Shared.encode(o));
        }

        public bool current(out bool playing, out int64 position_ms, out double rate) {
            playing = false;
            position_ms = 0;
            rate = 1.0;
            string? text = state.get("s");
            if (text == null) return false;
            var o = Shared.decode(text);
            if (o == null) return false;
            playing = o.get_boolean_member_with_default("p", false);
            rate = o.get_double_member_with_default("r", 1.0);
            position_ms = o.get_int_member_with_default("pos", 0);
            if (playing) {
                int64 elapsed = get_real_time() / 1000 - o.get_int_member_with_default("t", 0);
                if (elapsed > 0 && elapsed < 24 * 3600 * 1000) position_ms += (int64) (elapsed * rate);
            }
            return true;
        }

        public static bool needs_seek(int64 local_ms, int64 shared_ms) {
            return (local_ms - shared_ms).abs() > DRIFT_MS;
        }

        private void emit_state(string author) {
            bool playing;
            int64 position;
            double rate;
            if (current(out playing, out position, out rate)) remote_state(playing, position, rate, author);
        }

        public async void stop() {
            yield session.stop();
            close();
        }

        private void close() {
            if (raw_id != 0) Client.get_default().disconnect(raw_id);
            raw_id = 0;
        }
    }
}
