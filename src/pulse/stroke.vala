namespace Singularity.Pulse {

    public class Stroke : Object {
        public Recognizer recognizer { get; construct; }
        public Gee.List<Gesture>? gestures { get; set; default = null; }
        public Match? match { get; private set; default = null; }
        public bool cancelled { get; private set; default = false; }
        public bool active { get; private set; default = false; }
        public bool detect_scribble { get; set; default = true; }

        public signal void updated();

        private Point[] _points = {};
        private double x = 0.0;
        private double y = 0.0;
        private ScribbleDetector scribble = new ScribbleDetector();

        public Stroke(Recognizer recognizer) {
            Object(recognizer: recognizer);
        }

        public Point[] get_points() {
            return _points;
        }

        public void begin() {
            _points = { Point(0.0, 0.0) };
            x = 0.0;
            y = 0.0;
            match = null;
            cancelled = false;
            active = true;
            scribble.reset();
            scribble.feed(0.0, 0.0, now_ms());
            updated();
        }

        public void move_by(double dx, double dy) {
            move_to(x + dx, y + dy);
        }

        public void move_to(double nx, double ny) {
            if (!active) return;
            if (_points.length == 0) {
                _points = { Point(nx, ny) };
            }
            x = nx;
            y = ny;
            _points += Point(x, y);
            if (cancelled) {
                updated();
                return;
            }
            if (detect_scribble && scribble.feed(x, y, now_ms())) {
                cancelled = true;
                match = null;
                updated();
                return;
            }
            refresh();
            updated();
        }

        public void refresh() {
            if (cancelled || gestures == null) {
                match = null;
                return;
            }
            match = recognizer.recognize(_points, gestures);
        }

        public Match? finish() {
            active = false;
            Match? result = cancelled ? null : match;
            updated();
            return result;
        }

        public void reset() {
            active = false;
            _points = {};
            match = null;
            cancelled = false;
            updated();
        }

        private static int64 now_ms() {
            return GLib.get_monotonic_time() / 1000;
        }
    }
}
