namespace Singularity.Remote {

    public enum GuestMessage {
        OPEN = 1,
        FRAME = 2,
        CLOSE = 3,
        TITLE = 4,
        BUFFER = 5,
        FORGET = 6,
        SCENE = 7,
        APPS = 8,
        INSTALLED = 10,
        MICROPHONE = 11,
        POINTER = 16,
        SCROLL = 17,
        KEY = 18,
        CLOSE_REQUEST = 19,
        DONE = 20,
        LAUNCH = 21,
        INSTALL = 22,
        RESIZE = 23,
        ALLOW_MICROPHONE = 24,
        THEME = 25,
        POWER_OFF = 26;

        public const int SIZE = 32;
        public const uint FRAMES_ATTACHED = 1;
        public const uint MOST_APPS = 1024;
        public const uint64 MOST_APP_BYTES = 256 * 1024 * 1024;
    }

    public class GuestApp : Object {
        public string package_name { get; construct; }
        public string label { get; construct; }
        public Bytes icon { get; construct; }

        public GuestApp (string package_name, string label, Bytes icon) {
            Object (package_name: package_name, label: label, icon: icon);
        }

        /**
         * Reads a description of an app: its package and its label, each
         * ended by a zero byte, then its icon. Returns null when it is not
         * one or the package is not a valid Android package name.
         */
        public static GuestApp? parse (uint8[] description) {
            int first = index_of_zero (description, 0);
            if (first <= 0) return null;
            int second = index_of_zero (description, first + 1);
            if (second < 0) return null;
            var package_name = ((string) description[0:first]).make_valid (first);
            var label = ((string) description[first + 1:second]).make_valid (second - first - 1);
            if (!GuestLink.valid_package (package_name)) return null;
            return new GuestApp (package_name, label.strip () != "" ? label : package_name,
                new Bytes (description[second + 1:description.length]));
        }

        private static int index_of_zero (uint8[] data, int from) {
            for (int i = from; i < data.length; i++) {
                if (data[i] == 0) return i;
            }
            return -1;
        }
    }

    public class GuestLink : Object {
        public string path { get; construct; }
        public bool connected { get; private set; }
        public bool ready { get; private set; }

        public signal void head_opened (GuestSession session);
        public signal void apps_changed (GenericArray<GuestApp> apps);
        public signal void installed (bool done, string message);

        /**
         * Emitted when the guest starts or stops recording; answer with
         * `allow_microphone`, as the host's microphone stays closed until
         * the guest is allowed to hear it.
         */
        public signal void microphone_wanted (bool recording);
        public signal void closed (Error? error);

        private Socket? socket;
        private SocketSource? source;
        private uint8[] pending = {};
        private Queue<int> descriptors = new Queue<int> ();
        private Gee.HashMap<uint, GuestSession> sessions = new Gee.HashMap<uint, GuestSession> ();
        private ulong accent_handler = 0;
        private ulong scheme_handler = 0;

        public GuestLink (string path) {
            Object (path: path);
        }

        public void start () throws Error {
            socket = new Socket (SocketFamily.UNIX, SocketType.STREAM, SocketProtocol.DEFAULT);
            socket.connect (new UnixSocketAddress (path));
            socket.blocking = false;
            source = socket.create_source (IOCondition.IN | IOCondition.HUP | IOCondition.ERR);
            source.set_callback ((s, condition) => readable ());
            source.attach (MainContext.get_thread_default ());
            connected = true;
            var style = Singularity.Style.StyleManager.get_default ();
            accent_handler = style.notify["accent-hex"].connect (send_theme);
            scheme_handler = style.scheme_changed.connect (send_theme);
            send_theme ();
        }

        private void send_theme () {
            if (socket == null) return;
            var style = Singularity.Style.StyleManager.get_default ();
            Sit.RGBA accent = {};
            if (!accent.parse (style.accent_hex)) return;
            uint rgb = ((uint) Math.round (accent.red * 255) << 16)
                | ((uint) Math.round (accent.green * 255) << 8)
                | (uint) Math.round (accent.blue * 255);
            send ({ GuestMessage.THEME, 0, rgb, style.dark ? 1u : 0u });
        }

        public void stop () {
            finish (null);
        }

        public void launch (string package_name) {
            if (socket == null) return;
            var name = package_name.data;
            int padded = (name.length + 3) & ~3;
            var record = new uint8[GuestMessage.SIZE + padded];
            put (record, 0, GuestMessage.LAUNCH);
            put (record, 2, name.length);
            Memory.copy (&record[GuestMessage.SIZE], name, name.length);
            try {
                socket.send (record);
            } catch (Error e) {
                finish (e);
            }
        }

        /**
         * Asks the guest to install the Android package open as `fd`; the
         * outcome comes as `installed`. The descriptor stays the caller's.
         */
        public void install (int fd) throws Error {
            if (socket == null) throw new IOError.NOT_CONNECTED ("the guest is not running");
            var record = new uint8[GuestMessage.SIZE];
            put (record, 0, GuestMessage.INSTALL);
            var passed = new UnixFDList ();
            passed.append (fd);
            OutputVector[] vectors = { OutputVector () { buffer = record, size = record.length } };
            SocketControlMessage[] messages = { new UnixFDMessage.with_fd_list (passed) };
            socket.send_message (null, vectors, messages, SocketMsgFlags.NONE);
        }

        /**
         * Asks the guest to close its apps and turn itself off; the link
         * closes once it has.
         */
        public void power_off () {
            send ({ GuestMessage.POWER_OFF });
        }

        /** Lets the guest hear the host's microphone, or stops it. */
        public void allow_microphone (bool allowed) {
            if (socket == null) return;
            send ({ GuestMessage.ALLOW_MICROPHONE, 0, allowed ? 1u : 0u });
        }

        private static void put (uint8[] record, int index, uint value) {
            for (int b = 0; b < 4; b++) record[index * 4 + b] = (uint8) (value >> (b * 8));
        }

        internal void send (uint[] fields) {
            if (socket == null) return;
            var record = new uint8[GuestMessage.SIZE];
            for (int i = 0; i < fields.length && i < GuestMessage.SIZE / 4; i++) {
                for (int b = 0; b < 4; b++) record[i * 4 + b] = (uint8) (fields[i] >> (b * 8));
            }
            try {
                socket.send (record);
            } catch (Error e) {
                finish (e);
            }
        }

        private bool readable () {
            if (socket == null) return Source.REMOVE;
            var buffer = new uint8[4096];
            InputVector[] vectors = { InputVector () { buffer = buffer, size = buffer.length } };
            SocketControlMessage[]? messages;
            int flags = 0;
            ssize_t got;
            try {
                got = socket.receive_message (null, vectors, out messages, ref flags);
            } catch (IOError.WOULD_BLOCK e) {
                return Source.CONTINUE;
            } catch (Error e) {
                finish (e);
                return Source.REMOVE;
            }
            if (got <= 0) {
                finish (null);
                return Source.REMOVE;
            }
            if (messages != null) {
                foreach (var message in messages) {
                    var fds = message as UnixFDMessage;
                    if (fds == null) continue;
                    foreach (int fd in fds.steal_fds ()) descriptors.push_tail (fd);
                }
            }
            uint8[] joined = new uint8[pending.length + got];
            Memory.copy (joined, pending, pending.length);
            Memory.copy (&joined[pending.length], buffer, got);
            int at = 0;
            while (socket != null && joined.length - at >= GuestMessage.SIZE) {
                int consumed = handle (joined[at:joined.length]);
                if (consumed == 0) break;
                at += consumed;
            }
            pending = joined[at:joined.length];
            return socket == null ? Source.REMOVE : Source.CONTINUE;
        }

        private static uint field (uint8[] record, int index) {
            int o = index * 4;
            return record[o] | (record[o + 1] << 8) | (record[o + 2] << 16) | (record[o + 3] << 24);
        }

        private int handle (uint8[] record) {
            uint head = field (record, 1);
            switch (field (record, 0)) {
                case GuestMessage.OPEN:
                    bool drawn = (field (record, 5) & GuestMessage.FRAMES_ATTACHED) != 0;
                    int fd = drawn ? take_descriptor () : -1;
                    var session = sessions[head];
                    bool fresh = session == null;
                    if (fresh) {
                        session = new GuestSession (this, head);
                        sessions[head] = session;
                    }
                    session.open ((int) field (record, 2), (int) field (record, 3), (int) field (record, 4), fd, !drawn);
                    if (fresh && session.active) head_opened (session);
                    return GuestMessage.SIZE;
                case GuestMessage.BUFFER:
                    int fd = take_descriptor ();
                    var session = sessions[head];
                    if (session != null) {
                        session.add_buffer (field (record, 2), fd);
                    } else if (fd >= 0) {
                        Posix.close (fd);
                    }
                    return GuestMessage.SIZE;
                case GuestMessage.FORGET:
                    var session = sessions[head];
                    if (session != null) session.forget_buffer (field (record, 2));
                    return GuestMessage.SIZE;
                case GuestMessage.SCENE:
                    uint count = field (record, 3);
                    if (count > 64) {
                        finish (new SessionError.FAILED ("a scene of %u planes".printf (count)));
                        return 0;
                    }
                    int total = GuestMessage.SIZE * (1 + (int) count);
                    if (record.length < total) return 0;
                    var layers = new GuestLayer[count];
                    for (int i = 0; i < count; i++) {
                        var at = record[GuestMessage.SIZE * (i + 1):GuestMessage.SIZE * (i + 2)];
                        layers[i] = GuestLayer () {
                            buffer = field (at, 0),
                            fourcc = field (at, 1),
                            x = (int) field (at, 2),
                            y = (int) field (at, 3),
                            width = field (at, 4),
                            height = field (at, 5),
                            stride = field (at, 6),
                            offset = field (at, 7)
                        };
                    }
                    var session = sessions[head];
                    if (session != null) {
                        session.show_scene (field (record, 2), layers);
                    } else {
                        send ({ GuestMessage.DONE, head, field (record, 2) });
                    }
                    return total;
                case GuestMessage.TITLE:
                    int length = (int) field (record, 2);
                    int total = GuestMessage.SIZE + ((length + 3) & ~3);
                    if (record.length < total) return 0;
                    var text = ((string) record[GuestMessage.SIZE:GuestMessage.SIZE + length]).make_valid (length);
                    var session = sessions[head];
                    if (session != null) session.name (text);
                    return total;
                case GuestMessage.FRAME:
                    var session = sessions[head];
                    if (session != null) session.show (field (record, 2), (int) field (record, 3), (int) field (record, 4));
                    return GuestMessage.SIZE;
                case GuestMessage.APPS:
                    ready = true;
                    int fd = take_descriptor ();
                    if (fd >= 0) {
                        uint64 size = field (record, 3) | ((uint64) field (record, 4) << 32);
                        read_apps (fd, field (record, 2), size);
                    }
                    return GuestMessage.SIZE;
                case GuestMessage.MICROPHONE:
                    microphone_wanted (field (record, 2) == 1);
                    return GuestMessage.SIZE;
                case GuestMessage.INSTALLED:
                    int length = (int) field (record, 3);
                    int total = GuestMessage.SIZE + ((length + 3) & ~3);
                    if (record.length < total) return 0;
                    var said = ((string) record[GuestMessage.SIZE:GuestMessage.SIZE + length]).make_valid (length);
                    installed (field (record, 2) == 1, said);
                    return total;
                case GuestMessage.CLOSE:
                    GuestSession session;
                    if (sessions.unset (head, out session)) session.end (null);
                    return GuestMessage.SIZE;
                default:
                    return GuestMessage.SIZE;
            }
        }

        private void read_apps (int fd, uint count, uint64 size) {
            var apps = new GenericArray<GuestApp> ();
            if (size == 0 || size > GuestMessage.MOST_APP_BYTES || count > GuestMessage.MOST_APPS) {
                Posix.close (fd);
                apps_changed (apps);
                return;
            }
            void* mapping = Posix.mmap (null, (size_t) size, Posix.PROT_READ, Posix.MAP_SHARED, fd, 0);
            Posix.close (fd);
            if (mapping == Posix.MAP_FAILED) {
                warning ("the list of apps could not be mapped");
                return;
            }
            unowned uint8[] listed = (uint8[]) mapping;
            listed.length = (int) size;
            int at = 0;
            for (uint i = 0; i < count && at + 4 <= listed.length; i++) {
                uint length = field (listed[at:at + 4], 0);
                int start = at + 4;
                if (length > listed.length - start) break;
                var app = GuestApp.parse (listed[start:start + (int) length]);
                if (app != null) apps.add (app);
                at = start + (((int) length + 3) & ~3);
            }
            Posix.munmap (mapping, (size_t) size);
            apps_changed (apps);
        }

        public static bool valid_package (string name) {
            if (name.length == 0 || name.length > 255) return false;
            for (int i = 0; i < name.length; i++) {
                char c = name[i];
                if (!(c.isalnum () || c == '.' || c == '_')) return false;
            }
            return name[0] != '.' && !name.has_suffix (".");
        }

        private int take_descriptor () {
            return descriptors.is_empty () ? -1 : descriptors.pop_head ();
        }

        private void finish (Error? error) {
            if (socket == null) return;
            if (source != null) source.destroy ();
            source = null;
            try {
                socket.close ();
            } catch (Error e) {
            }
            socket = null;
            connected = false;
            ready = false;
            var style = Singularity.Style.StyleManager.get_default ();
            if (accent_handler != 0) style.disconnect (accent_handler);
            if (scheme_handler != 0) style.disconnect (scheme_handler);
            accent_handler = 0;
            scheme_handler = 0;
            while (!descriptors.is_empty ()) Posix.close (descriptors.pop_head ());
            foreach (var session in sessions.values) session.end (error);
            sessions.clear ();
            closed (error);
        }
    }

    internal struct GuestLayer {
        public uint buffer;
        public uint fourcc;
        public int x;
        public int y;
        public uint width;
        public uint height;
        public uint stride;
        public uint offset;
    }

    internal class GuestBuffer : Object {
        public int fd;

        public GuestBuffer (int fd) {
            this.fd = fd;
        }

        ~GuestBuffer () {
            if (fd >= 0) Posix.close (fd);
        }
    }

    internal class GuestScene : Object {
        public uint serial;
        public int held;
        public bool owed;
        public weak GuestSession? session;
    }

    internal class GuestHold : Object {
        public GuestScene scene;
        public GuestBuffer? buffer;

        public static void release (void* data) {
            var hold = (GuestHold) data;
            MainContext.@default ().invoke (() => {
                hold.scene.held--;
                hold.buffer = null;
                if (hold.scene.session != null) hold.scene.session.settle ();
                hold.unref ();
                return Source.REMOVE;
            });
        }
    }

    internal class GuestFrame : Object, Sit.Paintable {
        public int width;
        public int height;
        public Sit.Texture[] textures = {};
        public Graphene.Rect[] places = {};

        public int get_intrinsic_width () {
            return width;
        }

        public int get_intrinsic_height () {
            return height;
        }

        public Sit.PaintableFlags get_flags () {
            return Sit.PaintableFlags.STATIC_SIZE;
        }

        public void snapshot (Sit.SnapshotBase target, double w, double h) {
            var snapshot = (Sit.Snapshot) target;
            if (width <= 0 || height <= 0) return;
            float sx = (float) (w / width), sy = (float) (h / height);
            var filter = RemoteDisplay.filter_for (sx);
            for (int i = 0; i < textures.length; i++) {
                var place = places[i];
                var rect = Graphene.Rect ().init (place.origin.x * sx, place.origin.y * sy, place.size.width * sx, place.size.height * sy);
                snapshot.append_scaled_texture (textures[i], filter, rect);
            }
        }
    }

    public class GuestSession : RemoteSession {
        public uint head { get; construct; }
        public string app_id { get; private set; default = ""; }
        public Sit.RGBA? top_color { get; private set; default = null; }

        private const int64 EDGE_INTERVAL = 200000;
        private const int EDGE_ROW = 2;
        private uint edge_source = 0;
        private int64 edge_sampled = 0;
        private GuestBuffer? edge_buffer = null;
        private GuestLayer edge_layer;

        private weak GuestLink link;
        private void* mapping = null;
        private size_t mapped = 0;
        private int stride;
        private int buffer_size;
        private Framebuffer framebuffer = new Framebuffer ();
        private Gee.HashMap<uint, uint> keycodes = new Gee.HashMap<uint, uint> ();
        private bool layered;
        private Gee.HashMap<uint, GuestBuffer> buffers = new Gee.HashMap<uint, GuestBuffer> ();
        private Queue<GuestScene> scenes = new Queue<GuestScene> ();
        private bool warned;

        internal GuestSession (GuestLink link, uint head) {
            Object (host: link.path, port: (int) head, head: head);
            this.link = link;
        }

        public override void start () {
        }

        public override void stop () {
            request_close ();
        }

        public override void provide_credentials (string username, string password, string domain) {
        }

        public override void send_pointer (int x, int y, uint buttons) {
            if (!active) return;
            link.send ({ GuestMessage.POINTER, head, (uint) x.clamp (0, width - 1), (uint) y.clamp (0, height - 1), buttons });
        }

        public override void send_scroll (int x, int y, double dx, double dy) {
            int steps = (int) Math.round (dy);
            if (!active || steps == 0) return;
            link.send ({ GuestMessage.SCROLL, head, (uint) steps });
        }

        public override void send_key (uint keyval, uint keycode, bool pressed) {
            if (!active) return;
            uint code = keycode;
            if (pressed && code != 0) keycodes[keyval] = code;
            if (!pressed && code == 0) keycodes.unset (keyval, out code);
            if (code < 8) return;
            link.send ({ GuestMessage.KEY, head, code - 8, pressed ? 1u : 0u });
        }

        public override void send_clipboard (string text) {
        }

        public void request_close () {
            if (active) link.send ({ GuestMessage.CLOSE_REQUEST, head });
        }

        public override void request_size (int w, int h) {
            if (!active || !can_resize || w <= 0 || h <= 0) return;
            if (w == width && h == height) return;
            link.send ({ GuestMessage.RESIZE, head, (uint) w, (uint) h });
        }

        internal void open (int w, int h, int pitch, int fd, bool layers) {
            unmap ();
            layered = layers;
            can_resize = true;
            if (layered && w > 0 && h > 0) {
                width = w;
                height = h;
                if (!active) {
                    active = true;
                    ready ();
                }
                return;
            }
            if (fd < 0 || w <= 0 || h <= 0 || pitch < w * 4) {
                if (fd >= 0) Posix.close (fd);
                return;
            }
            stride = pitch;
            buffer_size = pitch * h;
            mapped = (size_t) buffer_size * 2;
            mapping = Posix.mmap (null, mapped, Posix.PROT_READ, Posix.MAP_SHARED, fd, 0);
            Posix.close (fd);
            if (mapping == Posix.MAP_FAILED) {
                mapping = null;
                mapped = 0;
                end (new SessionError.FAILED ("the frames of head %u could not be mapped".printf (head)));
                return;
            }
            framebuffer.resize (w, h);
            width = w;
            height = h;
            if (!active) {
                active = true;
                ready ();
            }
        }

        internal void name (string text) {
            var parts = text.split ("\n", 2);
            app_id = parts[0];
            desktop_name = parts.length > 1 ? parts[1] : parts[0];
        }

        internal void show (uint buffer, int first, int last) {
            if (mapping == null || buffer > 1) return;
            first = first.clamp (0, height - 1);
            last = last.clamp (first, height - 1);
            uint8* from = (uint8*) mapping + buffer * buffer_size;
            int row_bytes = width * 4;
            for (int row = first; row <= last; row++) {
                Memory.copy (&framebuffer.data[row * framebuffer.stride], from + row * stride, row_bytes);
            }
            framebuffer.add_damage (0, first, width, last - first + 1);
            var next = framebuffer.commit ();
            if (next != null) {
                texture = next;
                frame ();
            }
        }

        internal void add_buffer (uint id, int fd) {
            if (fd < 0) return;
            buffers[id] = new GuestBuffer (fd);
        }

        internal void forget_buffer (uint id) {
            buffers.unset (id);
        }

        internal void show_scene (uint serial, GuestLayer[] layers) {
            var scene = new GuestScene () { serial = serial, session = this };
            var next = new GuestFrame () { width = width, height = height };
            edge_buffer = null;
            var display = Sit.Display.get_default ();
            foreach (var layer in layers) {
                var buffer = buffers[layer.buffer];
                if (buffer == null || layer.width == 0 || layer.height == 0) continue;
                var builder = new Sit.DmabufTextureBuilder ();
                builder.display = display;
                builder.width = layer.width;
                builder.height = layer.height;
                builder.fourcc = layer.fourcc;
                builder.modifier = 0;
                builder.premultiplied = true;
                builder.n_planes = 1;
                builder.set_fd (0, buffer.fd);
                builder.set_stride (0, layer.stride);
                builder.set_offset (0, layer.offset);
                var hold = new GuestHold () { scene = scene, buffer = buffer };
                hold.ref ();
                Sit.Texture? made = null;
                try {
                    made = builder.build (GuestHold.release, hold);
                } catch (Error e) {
                    hold.unref ();
                    if (!warned) warning ("head %u: %s", head, e.message);
                    warned = true;
                    continue;
                }
                scene.held++;
                next.textures += made;
                next.places += Graphene.Rect ().init (layer.x, layer.y, layer.width, layer.height);
                if (layer.y <= 0 && layer.x <= width / 2 && layer.x + (int) layer.width > width / 2) {
                    edge_buffer = buffer;
                    edge_layer = layer;
                }
            }
            want_edge ();
            scenes.push_tail (scene);
            paintable = next;
            scene.owed = true;
            frame ();
            settle ();
        }

        internal void settle () {
            while (scenes.length > 1 && scenes.peek_head ().held == 0) scenes.pop_head ();
            var newest = scenes.peek_tail ();
            if (newest == null || scenes.length > 1 || !newest.owed || !active || link == null) return;
            newest.owed = false;
            link.send ({ GuestMessage.DONE, head, newest.serial });
        }

        private void want_edge () {
            if (edge_buffer == null || edge_source != 0) return;
            int64 wait = edge_sampled + EDGE_INTERVAL - get_monotonic_time ();
            if (wait <= 0) {
                sample_edge ();
                return;
            }
            edge_source = Timeout.add ((uint) (wait / 1000) + 1, () => {
                edge_source = 0;
                sample_edge ();
                return Source.REMOVE;
            });
        }

        private void sample_edge () {
            edge_sampled = get_monotonic_time ();
            var buffer = edge_buffer;
            edge_buffer = null;
            if (buffer == null) return;
            var layer = edge_layer;
            var color = EdgeColor.sample (buffer.fd, layer.fourcc, layer.width, layer.height, layer.stride, layer.offset,
                (uint) (EDGE_ROW - layer.y));
            if (!EdgeColor.same (color, top_color)) top_color = color;
        }

        internal void end (Error? error) {
            if (edge_source != 0) Source.remove (edge_source);
            edge_source = 0;
            edge_buffer = null;
            unmap ();
            paintable = null;
            buffers.clear ();
            scenes.clear ();
            if (!active) return;
            active = false;
            closed (error);
        }

        private void unmap () {
            if (mapping != null) Posix.munmap (mapping, mapped);
            mapping = null;
            mapped = 0;
        }
    }
}
