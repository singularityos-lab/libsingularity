namespace Singularity.Collab {

    public errordomain FileShareError {
        REFUSED,
        FAILED
    }

    public delegate void Whisper(string data);

    public class FileShare : Object {
        public const int CHUNK = 192 * 1024;
        public const int64 MAX_SIZE = 2LL * 1024 * 1024 * 1024;

        private class Incoming {
            public string path;
            public File destination;
            public FileOutputStream? stream;
            public int next;
            public int64 size;
            public int64 done;
            public SourceFunc? resume;
            public Error? error;
            public bool finished;
        }

        private class Upload {
            public File target;
            public File part;
            public FileOutputStream stream;
            public int next;
            public int64 done;
        }

        private Whisper whisper;
        public File? root { get; private set; default = null; }
        public bool accept_uploads { get; set; default = false; }
        private Gee.HashMap<string, Incoming> incoming = new Gee.HashMap<string, Incoming>();
        private Gee.HashMap<string, Upload> uploads = new Gee.HashMap<string, Upload>();

        public signal void progress(string path, int64 done, int64 total);
        public signal void uploaded(string path, string author);

        public FileShare(owned Whisper whisper) {
            this.whisper = (owned) whisper;
        }

        private File? single = null;
        private string single_name = "";

        public void serve(File folder) {
            root = folder;
            single = null;
        }

        public void serve_file(File file, string name) {
            root = file.get_parent();
            single = file;
            single_name = name;
        }

        public static bool valid_path(string path) {
            if (path == "" || path.has_prefix("/") || path.contains("\\")) return false;
            foreach (string part in path.split("/")) {
                if (part == "" || part == "." || part == "..") return false;
            }
            return true;
        }

        public File? resolve(string path) {
            if (root == null || !valid_path(path)) return null;
            if (single != null) return path == single_name ? single : null;
            var file = root;
            foreach (string part in path.split("/")) {
                file = file.get_child(part);
                try {
                    var info = file.query_info(FileAttribute.STANDARD_TYPE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                    if (info.get_file_type() == FileType.SYMBOLIC_LINK) return null;
                } catch (Error e) {
                    if (!(e is IOError.NOT_FOUND)) return null;
                }
            }
            return file;
        }

        private void send(Json.Object o) {
            whisper(Shared.encode(o));
        }

        private static Json.Object message(string kind, string id) {
            var o = new Json.Object();
            o.set_string_member("fs", kind);
            o.set_string_member("id", id);
            return o;
        }

        public async void fetch(string path, File destination, Cancellable? cancellable = null) throws Error {
            if (!valid_path(path)) throw new FileShareError.REFUSED("invalid path");
            string id = Uuid.string_random();
            var job = new Incoming();
            job.path = path;
            job.destination = destination;
            job.resume = fetch.callback;
            incoming[id] = job;
            var ask = message("get", id);
            ask.set_string_member("path", path);
            send(ask);
            ulong cancel_id = 0;
            if (cancellable != null) {
                cancel_id = cancellable.connect(() => {
                    Idle.add(() => {
                        finish(id, new IOError.CANCELLED("cancelled"));
                        return Source.REMOVE;
                    });
                });
            }
            yield;
            if (cancellable != null) cancellable.disconnect(cancel_id);
            if (job.error != null) throw job.error;
        }

        public async void upload(File source, string path, bool replace = false, Cancellable? cancellable = null) throws Error {
            if (!valid_path(path)) throw new FileShareError.REFUSED("invalid path");
            var info = yield source.query_info_async(FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE, Priority.DEFAULT, cancellable);
            int64 size = info.get_size();
            if (size > MAX_SIZE) throw new FileShareError.REFUSED("file too large");
            var input = yield source.read_async(Priority.DEFAULT, cancellable);
            string id = Uuid.string_random();
            int index = 0;
            int64 done = 0;
            while (true) {
                var bytes = yield input.read_bytes_async(CHUNK, Priority.DEFAULT, cancellable);
                bool last = bytes.get_size() < CHUNK;
                var m = message("put", id);
                m.set_string_member("path", path);
                m.set_int_member("i", index++);
                m.set_int_member("size", size);
                m.set_boolean_member("last", last);
                m.set_boolean_member("replace", replace);
                m.set_string_member("d", Base64.encode(bytes.get_data()));
                send(m);
                done += (int64) bytes.get_size();
                progress(path, done, size);
                if (last) break;
                Idle.add(upload.callback);
                yield;
            }
            yield input.close_async(Priority.DEFAULT, null);
        }

        public void handle(string author, string data) {
            var o = Shared.decode(data);
            if (o == null || !o.has_member("fs")) return;
            string id = o.get_string_member_with_default("id", "");
            if (id == "") return;
            switch (o.get_string_member("fs")) {
                case "get":
                    if (root != null) send_file.begin(id, o.get_string_member_with_default("path", ""));
                    break;
                case "chunk":
                    receive_chunk(id, o);
                    break;
                case "error":
                    if (incoming.has_key(id)) finish(id, new FileShareError.REFUSED(o.get_string_member_with_default("reason", "refused")));
                    break;
                case "put":
                    receive_upload(id, author, o);
                    break;
                default:
                    break;
            }
        }

        private async void send_file(string id, string path) {
            var file = resolve(path);
            try {
                if (file == null) throw new FileShareError.REFUSED("not shared");
                var info = yield file.query_info_async(FileAttribute.STANDARD_TYPE + "," + FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                if (info.get_file_type() != FileType.REGULAR) throw new FileShareError.REFUSED("not a file");
                int64 size = info.get_size();
                if (size > MAX_SIZE) throw new FileShareError.REFUSED("file too large");
                var input = yield file.read_async();
                int index = 0;
                while (true) {
                    var bytes = yield input.read_bytes_async(CHUNK);
                    bool last = bytes.get_size() < CHUNK;
                    var m = message("chunk", id);
                    m.set_int_member("i", index++);
                    m.set_int_member("size", size);
                    m.set_boolean_member("last", last);
                    m.set_string_member("d", Base64.encode(bytes.get_data()));
                    send(m);
                    if (last) break;
                    Idle.add(send_file.callback);
                    yield;
                }
                yield input.close_async();
            } catch (Error e) {
                var m = message("error", id);
                m.set_string_member("reason", e.message);
                send(m);
            }
        }

        private void receive_chunk(string id, Json.Object o) {
            var job = incoming[id];
            if (job == null || job.finished) return;
            try {
                int index = (int) o.get_int_member_with_default("i", -1);
                if (index != job.next) throw new FileShareError.FAILED("lost part of the file");
                job.next++;
                job.size = o.get_int_member_with_default("size", 0);
                if (job.stream == null) {
                    job.stream = job.destination.replace(null, false, FileCreateFlags.REPLACE_DESTINATION);
                }
                uint8[] bytes = Base64.decode(o.get_string_member_with_default("d", ""));
                if (job.done + bytes.length > job.size) throw new FileShareError.FAILED("the file grew while sending");
                size_t written;
                job.stream.write_all(bytes, out written);
                job.done += bytes.length;
                progress(job.path, job.done, job.size);
                if (o.get_boolean_member_with_default("last", false)) {
                    job.stream.close();
                    finish(id, null);
                }
            } catch (Error e) {
                finish(id, e);
            }
        }

        private void finish(string id, Error? error) {
            var job = incoming[id];
            if (job == null || job.finished) return;
            job.finished = true;
            job.error = error;
            incoming.unset(id);
            if (error != null) {
                try {
                    if (job.stream != null) job.stream.close();
                    job.destination.delete();
                } catch (Error e) {
                }
            }
            if (job.resume != null) {
                var resume = (owned) job.resume;
                resume();
            }
        }

        private void receive_upload(string id, string author, Json.Object o) {
            if (root == null || single != null || !accept_uploads) return;
            var up = uploads[id];
            try {
                int index = (int) o.get_int_member_with_default("i", -1);
                if (up == null) {
                    if (index != 0) return;
                    string path = o.get_string_member_with_default("path", "");
                    var target = resolve(path);
                    if (target == null) throw new FileShareError.REFUSED("not shared");
                    if (o.get_int_member_with_default("size", 0) > MAX_SIZE) throw new FileShareError.REFUSED("file too large");
                    var parent = target.get_parent();
                    if (parent != null && !parent.query_exists()) parent.make_directory_with_parents();
                    up = new Upload();
                    up.target = target;
                    up.part = parent.get_child(".%s.part-%s".printf(target.get_basename(), id.substring(0, 8)));
                    up.stream = up.part.replace(null, false, FileCreateFlags.PRIVATE);
                    uploads[id] = up;
                }
                if (index != up.next) throw new FileShareError.FAILED("lost part of the file");
                up.next++;
                uint8[] bytes = Base64.decode(o.get_string_member_with_default("d", ""));
                up.done += bytes.length;
                if (up.done > MAX_SIZE) throw new FileShareError.REFUSED("file too large");
                size_t written;
                up.stream.write_all(bytes, out written);
                if (!o.get_boolean_member_with_default("last", false)) return;
                up.stream.close();
                if (o.get_boolean_member_with_default("replace", false)) up.part.move(up.target, FileCopyFlags.OVERWRITE);
                else up.part.move(free_name(up.target), FileCopyFlags.NONE);
                uploads.unset(id);
                uploaded(o.get_string_member_with_default("path", ""), author);
            } catch (Error e) {
                warning("collab: upload refused: %s", e.message);
                if (up != null) {
                    try {
                        up.stream.close();
                        up.part.delete();
                    } catch (Error ignored) {
                    }
                    uploads.unset(id);
                }
            }
        }

        private static File free_name(File wanted) {
            if (!wanted.query_exists()) return wanted;
            string name = wanted.get_basename();
            string stem = name;
            string ext = "";
            int dot = name.last_index_of_char('.');
            if (dot > 0) {
                stem = name.substring(0, dot);
                ext = name.substring(dot);
            }
            var parent = wanted.get_parent();
            for (int n = 2; ; n++) {
                var candidate = parent.get_child("%s (%d)%s".printf(stem, n, ext));
                if (!candidate.query_exists()) return candidate;
            }
        }
    }
}
