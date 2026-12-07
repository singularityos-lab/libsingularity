namespace Singularity.Collab {

    public class SharedFolders : Object {
        private static SharedFolders? instance = null;
        private Gee.ArrayList<SharedFolder> folders = new Gee.ArrayList<SharedFolder>();

        public signal void added(SharedFolder folder);
        public signal void removed(SharedFolder folder);

        public static SharedFolders get_default() {
            if (instance == null) instance = new SharedFolders();
            return instance;
        }

        public Gee.List<SharedFolder> list() {
            return folders.read_only_view;
        }

        public SharedFolder? for_account(string account_id) {
            foreach (var f in folders) {
                if (f.account.id == account_id) return f;
            }
            return null;
        }

        public SharedFolder? hosting(File folder) {
            foreach (var f in folders) {
                if (f.hosting && f.folder != null && f.folder.equal(folder)) return f;
            }
            return null;
        }

        internal void add(SharedFolder folder) {
            if (folder in folders) return;
            folders.add(folder);
            added(folder);
        }

        internal void remove(SharedFolder folder) {
            if (!folders.remove(folder)) return;
            removed(folder);
        }
    }

    public class SharedFolder : Object, Accounts.CloudDrive {
        public const string KIND = "Folder";
        public const int MAX_ENTRIES = 20000;

        public Session session { get; private set; }
        public bool hosting { get; private set; }
        public File? folder { get; private set; default = null; }
        public string owner { get; private set; default = ""; }
        public bool read_only { get; private set; default = false; }
        private Record record;
        private Document entries;
        private FileShare files;
        private Accounts.Account _account;
        private Gee.HashMap<string, FileMonitor> monitors = new Gee.HashMap<string, FileMonitor>();
        private uint rescan_id = 0;
        private ulong raw_id = 0;

        public signal void changed();

        public Accounts.Account account {
            get { return _account; }
        }

        public string root_id {
            get { return ""; }
        }

        private SharedFolder(string title, bool hosting) {
            this.hosting = hosting;
            record = new Record();
            entries = new Document();
            record.add("entries", entries);
            session = new Session(KIND, title, record);
            files = new FileShare((data) => {
                if (session.id != "") Client.get_default().whisper(session.id, data);
            });
            entries.changed.connect(() => changed());
            raw_id = Client.get_default().raw.connect((sid, author, data) => {
                if (sid == session.id) files.handle(author, data);
            });
            files.uploaded.connect((path, author) => schedule_rescan());
            session.closed.connect(() => close());
            register_drive();
        }

        private void register_drive() {
            if (_account == null) _account = new Accounts.Account("collab-" + Uuid.string_random());
            var data = new HashTable<string, Variant>(str_hash, str_equal);
            data.insert("provider", "nearby");
            data.insert("provider-name", _("Shared Folder"));
            data.insert("display-name", session.title);
            data.insert("identity", hosting ? "" : owner);
            data.insert("icon", "folder-remote");
            data.insert("capabilities", new Variant.strv({ "files" }));
            data.insert("enabled", new Variant.strv({ "files" }));
            _account.update(data);
        }

        public static SharedFolder host(File folder, bool read_only, string? title = null) {
            var f = new SharedFolder(title ?? folder.get_basename(), true);
            f.folder = folder;
            f.read_only = read_only;
            f.files.serve(folder);
            f.files.accept_uploads = !read_only;
            f.entries.load_values(scan(folder));
            f.watch(folder);
            return f;
        }

        public static SharedFolder join(string session_id, string title, string snapshot, string role, string from) {
            var f = new SharedFolder(title, false);
            f.owner = from;
            f.read_only = role == "view";
            f.record.load(snapshot);
            f.session.join(session_id, from);
            f.register_drive();
            SharedFolders.get_default().add(f);
            return f;
        }

        public void invite(Sit.Widget anchor, owned PersonPicked? shared = null) {
            var done = (owned) shared;
            Client.pick(anchor, true, (person) => {
                session.share_with.begin(person, read_only, (obj, res) => {
                    try {
                        session.share_with.end(res);
                        SharedFolders.get_default().add(this);
                        if (done != null) done(person);
                    } catch (Error e) {
                        warning("collab: %s", e.message);
                    }
                });
            });
        }

        public async void stop() {
            yield session.stop();
            close();
        }

        private void close() {
            foreach (var m in monitors.values) m.cancel();
            monitors.clear();
            if (rescan_id != 0) Source.remove(rescan_id);
            rescan_id = 0;
            if (raw_id != 0) Client.get_default().disconnect(raw_id);
            raw_id = 0;
            SharedFolders.get_default().remove(this);
        }

        private static string entry_value(bool dir, int64 size, int64 modified) {
            var o = new Json.Object();
            o.set_boolean_member("d", dir);
            o.set_int_member("s", size);
            o.set_int_member("m", modified);
            return Shared.encode(o);
        }

        public static Gee.Map<string, string> scan(File folder) {
            var found = new Gee.HashMap<string, string>();
            scan_into(folder, "", found);
            return found;
        }

        private static void scan_into(File dir, string prefix, Gee.Map<string, string> found) {
            try {
                var it = dir.enumerate_children("standard::name,standard::type,standard::size,time::modified",
                    FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                FileInfo? info;
                while ((info = it.next_file()) != null && found.size < MAX_ENTRIES) {
                    var type = info.get_file_type();
                    if (type != FileType.REGULAR && type != FileType.DIRECTORY) continue;
                    string name = info.get_name();
                    if (name.has_prefix(".") && name.contains(".part-")) continue;
                    string rel = prefix == "" ? name : prefix + "/" + name;
                    var when = info.get_modification_date_time();
                    found[rel] = entry_value(type == FileType.DIRECTORY, type == FileType.DIRECTORY ? -1 : info.get_size(),
                        when != null ? when.to_unix() : 0);
                    if (type == FileType.DIRECTORY) scan_into(dir.get_child(name), rel, found);
                }
            } catch (Error e) {
                debug("collab: %s", e.message);
            }
        }

        private void watch(File dir) {
            string key = dir.get_path() ?? dir.get_uri();
            if (monitors.has_key(key) || monitors.size >= 512) return;
            try {
                var m = dir.monitor_directory(FileMonitorFlags.WATCH_MOVES, null);
                m.changed.connect(() => schedule_rescan());
                monitors[key] = m;
                var it = dir.enumerate_children("standard::name,standard::type", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                FileInfo? info;
                while ((info = it.next_file()) != null) {
                    if (info.get_file_type() == FileType.DIRECTORY) watch(dir.get_child(info.get_name()));
                }
            } catch (Error e) {
                debug("collab: %s", e.message);
            }
        }

        private void schedule_rescan() {
            if (!hosting || folder == null) return;
            if (rescan_id != 0) Source.remove(rescan_id);
            rescan_id = Timeout.add(300, () => {
                rescan_id = 0;
                if (entries.update(scan(folder)) > 0) changed();
                watch(folder);
                return Source.REMOVE;
            });
        }

        private Accounts.CloudEntry? entry_for(string rel, string? value) {
            if (value == null) return null;
            var o = Shared.decode(value);
            if (o == null) return null;
            var e = new Accounts.CloudEntry();
            e.id = rel;
            int slash = rel.last_index_of_char('/');
            e.parent_id = slash > 0 ? rel.substring(0, slash) : "";
            e.name = slash >= 0 ? rel.substring(slash + 1) : rel;
            e.is_folder = o.get_boolean_member_with_default("d", false);
            e.size = o.get_int_member_with_default("s", -1);
            int64 m = o.get_int_member_with_default("m", 0);
            if (m > 0) e.modified = new DateTime.from_unix_local(m);
            e.etag = "%lld-%lld".printf(e.size, m);
            return e;
        }

        public async Gee.List<Accounts.CloudEntry> list(string folder_id, Cancellable? cancellable = null) throws Error {
            var result = new Gee.ArrayList<Accounts.CloudEntry>();
            foreach (var kv in entries.values().entries) {
                var e = entry_for(kv.key, kv.value);
                if (e != null && e.parent_id == folder_id) result.add(e);
            }
            result.sort((a, b) => {
                if (a.is_folder != b.is_folder) return a.is_folder ? -1 : 1;
                return a.name.collate(b.name);
            });
            return result;
        }

        public async Accounts.CloudEntry stat(string id, Cancellable? cancellable = null) throws Error {
            if (id == "") {
                var top = new Accounts.CloudEntry();
                top.name = session.title;
                top.is_folder = true;
                return top;
            }
            var e = entry_for(id, entries.get(id));
            if (e == null) throw new IOError.NOT_FOUND(_("This file is no longer shared"));
            return e;
        }

        public async void download(Accounts.CloudEntry entry, File destination, Cancellable? cancellable = null, Accounts.TransferProgress? progress = null) throws Error {
            if (hosting) {
                var source = files.resolve(entry.id);
                if (source == null) throw new IOError.NOT_FOUND(_("This file is no longer shared"));
                yield source.copy_async(destination, FileCopyFlags.OVERWRITE, Priority.DEFAULT, cancellable);
                return;
            }
            var part = destination.get_parent().get_child("." + destination.get_basename() + ".part");
            ulong id = 0;
            if (progress != null) {
                id = files.progress.connect((path, done, total) => {
                    if (path == entry.id) progress(done, total);
                });
            }
            try {
                yield files.fetch(entry.id, part, cancellable);
                part.move(destination, FileCopyFlags.OVERWRITE);
            } finally {
                if (id != 0) files.disconnect(id);
            }
        }

        public async void download_to(Accounts.CloudEntry entry, OutputStream output, Cancellable? cancellable = null, Accounts.TransferProgress? progress = null) throws Error {
            FileIOStream io;
            var temp = File.new_tmp("shared-XXXXXX", out io);
            yield io.close_async();
            try {
                yield download(entry, temp, cancellable, progress);
                var input = yield temp.read_async(Priority.DEFAULT, cancellable);
                yield output.splice_async(input, OutputStreamSpliceFlags.CLOSE_SOURCE, Priority.DEFAULT, cancellable);
            } finally {
                try {
                    temp.delete();
                } catch (Error e) {
                }
            }
        }

        private async Accounts.CloudEntry put(string path, File source, bool replace, Cancellable? cancellable, Accounts.TransferProgress? progress) throws Error {
            if (hosting) {
                var target = files.resolve(path);
                if (target == null) throw new IOError.PERMISSION_DENIED(_("This name cannot be used here"));
                yield source.copy_async(target, FileCopyFlags.OVERWRITE, Priority.DEFAULT, cancellable);
                schedule_rescan();
            } else {
                if (read_only) throw new IOError.PERMISSION_DENIED(_("%s shared this folder to view only").printf(owner));
                ulong id = 0;
                if (progress != null) {
                    id = files.progress.connect((p, done, total) => {
                        if (p == path) progress(done, total);
                    });
                }
                try {
                    yield files.upload(source, path, replace, cancellable);
                } finally {
                    if (id != 0) files.disconnect(id);
                }
            }
            var info = yield source.query_info_async(FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE, Priority.DEFAULT, cancellable);
            var e = new Accounts.CloudEntry();
            e.id = path;
            int slash = path.last_index_of_char('/');
            e.parent_id = slash > 0 ? path.substring(0, slash) : "";
            e.name = slash >= 0 ? path.substring(slash + 1) : path;
            e.size = info.get_size();
            return e;
        }

        public async Accounts.CloudEntry upload(string folder_id, string name, File source, Cancellable? cancellable = null, Accounts.TransferProgress? progress = null) throws Error {
            string path = folder_id == "" ? name : folder_id + "/" + name;
            if (!FileShare.valid_path(path)) throw new IOError.INVALID_FILENAME(_("This name cannot be used here"));
            return yield put(path, source, false, cancellable, progress);
        }

        public async Accounts.CloudEntry replace(Accounts.CloudEntry entry, File source, Cancellable? cancellable = null, Accounts.TransferProgress? progress = null) throws Error {
            return yield put(entry.id, source, true, cancellable, progress);
        }

        private Error owner_only() {
            return new IOError.NOT_SUPPORTED(_("Only %s can change this in the shared folder").printf(hosting ? _("you") : owner));
        }

        public async Accounts.CloudEntry rename(Accounts.CloudEntry entry, string new_name, Cancellable? cancellable = null) throws Error {
            throw owner_only();
        }

        public async Accounts.CloudEntry move(Accounts.CloudEntry entry, string folder_id, string? new_name = null, Cancellable? cancellable = null) throws Error {
            throw owner_only();
        }

        public async void delete(Accounts.CloudEntry entry, Cancellable? cancellable = null) throws Error {
            throw owner_only();
        }

        public async Accounts.CloudEntry create_folder(string parent_id, string name, Cancellable? cancellable = null) throws Error {
            throw owner_only();
        }
    }
}
