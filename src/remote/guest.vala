namespace Singularity.Remote {

    public enum GuestMessage {
        OPEN = 1,
        FRAME = 2,
        CLOSE = 3,
        TITLE = 4,
        BUFFER = 5,
        FORGET = 6,
        SCENE = 7,
        POINTER = 16,
        SCROLL = 17,
        KEY = 18,
        CLOSE_REQUEST = 19,
        DONE = 20;

        public const int SIZE = 32;
        public const uint FRAMES_ATTACHED = 1;
    }

    public class GuestLink : Object {
        public string path { get; construct; }
        public bool connected { get; private set; }

        public signal void head_opened (GuestSession session);
        public signal void closed (Error? error);

        private Socket? socket;
        private SocketSource? source;
        private uint8[] pending = {};
        private Queue<int> descriptors = new Queue<int> ();
        private Gee.HashMap<uint, GuestSession> sessions = new Gee.HashMap<uint, GuestSession> ();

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
        }

        public void stop () {
            finish (null);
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
                case GuestMessage.CLOSE:
                    GuestSession session;
                    if (sessions.unset (head, out session)) session.end (null);
                    return GuestMessage.SIZE;
                default:
                    return GuestMessage.SIZE;
            }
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

    internal class GuestFrame : Object, Gdk.Paintable {
        public int width;
        public int height;
        public Gdk.Texture[] textures = {};
        public Graphene.Rect[] places = {};

        public int get_intrinsic_width () {
            return width;
        }

        public int get_intrinsic_height () {
            return height;
        }

        public Gdk.PaintableFlags get_flags () {
            return Gdk.PaintableFlags.STATIC_SIZE;
        }

        public void snapshot (Gdk.Snapshot target, double w, double h) {
            var snapshot = (Gtk.Snapshot) target;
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

        internal void open (int w, int h, int pitch, int fd, bool layers) {
            unmap ();
            layered = layers;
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
            var display = Gdk.Display.get_default ();
            foreach (var layer in layers) {
                var buffer = buffers[layer.buffer];
                if (buffer == null || layer.width == 0 || layer.height == 0) continue;
                var builder = new Gdk.DmabufTextureBuilder ();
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
                Gdk.Texture? made = null;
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
            }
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

        internal void end (Error? error) {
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
