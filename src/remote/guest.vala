namespace Singularity.Remote {

    public enum GuestMessage {
        OPEN = 1,
        FRAME = 2,
        CLOSE = 3,
        TITLE = 4,
        POINTER = 16,
        SCROLL = 17,
        KEY = 18,
        CLOSE_REQUEST = 19;

        public const int SIZE = 32;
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
                    int fd = descriptors.is_empty () ? -1 : descriptors.pop_head ();
                    var session = sessions[head];
                    bool fresh = session == null;
                    if (fresh) {
                        session = new GuestSession (this, head);
                        sessions[head] = session;
                    }
                    session.open ((int) field (record, 2), (int) field (record, 3), (int) field (record, 4), fd);
                    if (fresh && session.active) head_opened (session);
                    return GuestMessage.SIZE;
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

        internal void open (int w, int h, int pitch, int fd) {
            unmap ();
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

        internal void end (Error? error) {
            unmap ();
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
