namespace Singularity.Pulse {

    public struct Point {
        public double x;
        public double y;

        public Point(double x, double y) {
            this.x = x;
            this.y = y;
        }
    }

    public class Match : Object {
        public Gesture gesture { get; construct; }
        public double score { get; construct; }

        public Match(Gesture gesture, double score) {
            Object(gesture: gesture, score: score);
        }
    }

    public class Recognizer : Object {
        public const int SAMPLES = 64;
        public const double MIN_LENGTH = 48.0;
        private const double ANGLE_RANGE = 0.44;
        private const double ANGLE_PRECISION = 0.035;
        private const double PHI = 0.6180339887498949;
        private const double STRICT = 0.93;
        private const double LOOSE = 0.70;

        public double tolerance { get; set; default = 0.5; }

        public double threshold {
            get {
                double t = tolerance.clamp(0.0, 1.0);
                return STRICT - (STRICT - LOOSE) * t;
            }
        }

        public static double path_length(Point[] points) {
            double length = 0.0;
            for (int i = 1; i < points.length; i++) {
                length += distance(points[i - 1], points[i]);
            }
            return length;
        }

        public static Point[]? normalize(Point[] raw) {
            if (raw.length < 2 || path_length(raw) < MIN_LENGTH) return null;
            Point[] points = resample(raw, SAMPLES);
            double min_x = double.MAX, min_y = double.MAX;
            double max_x = -double.MAX, max_y = -double.MAX;
            foreach (var p in points) {
                min_x = double.min(min_x, p.x);
                min_y = double.min(min_y, p.y);
                max_x = double.max(max_x, p.x);
                max_y = double.max(max_y, p.y);
            }
            double size = double.max(max_x - min_x, max_y - min_y);
            if (size <= 0.0) return null;
            Point c = centroid(points);
            for (int i = 0; i < points.length; i++) {
                points[i] = Point((points[i].x - c.x) / size, (points[i].y - c.y) / size);
            }
            return points;
        }

        public static double score(Point[] candidate, Point[] template) {
            if (candidate.length != template.length || candidate.length == 0) return 0.0;
            double a = -ANGLE_RANGE;
            double b = ANGLE_RANGE;
            double x1 = PHI * a + (1.0 - PHI) * b;
            double x2 = (1.0 - PHI) * a + PHI * b;
            double f1 = distance_at_angle(candidate, template, x1);
            double f2 = distance_at_angle(candidate, template, x2);
            while (Math.fabs(b - a) > ANGLE_PRECISION) {
                if (f1 < f2) {
                    b = x2;
                    x2 = x1;
                    f2 = f1;
                    x1 = PHI * a + (1.0 - PHI) * b;
                    f1 = distance_at_angle(candidate, template, x1);
                } else {
                    a = x1;
                    x1 = x2;
                    f1 = f2;
                    x2 = (1.0 - PHI) * a + PHI * b;
                    f2 = distance_at_angle(candidate, template, x2);
                }
            }
            double best = double.min(f1, f2);
            return (1.0 - best / (0.5 * Math.sqrt(2.0))).clamp(0.0, 1.0);
        }

        public Match? recognize(Point[] raw, Gee.List<Gesture> gestures) {
            Point[]? candidate = normalize(raw);
            if (candidate == null) return null;
            Gesture? best = null;
            double best_score = 0.0;
            foreach (var gesture in gestures) {
                foreach (var sample in gesture.samples) {
                    double s = score(candidate, sample.points);
                    if (s > best_score) {
                        best_score = s;
                        best = gesture;
                    }
                }
            }
            if (best == null || best_score < threshold) return null;
            return new Match(best, best_score);
        }

        private static double distance(Point a, Point b) {
            return Math.hypot(b.x - a.x, b.y - a.y);
        }

        private static Point centroid(Point[] points) {
            double x = 0.0, y = 0.0;
            foreach (var p in points) {
                x += p.x;
                y += p.y;
            }
            return Point(x / points.length, y / points.length);
        }

        private static Point[] resample(Point[] raw, int count) {
            double interval = path_length(raw) / (count - 1);
            Point[] output = { raw[0] };
            double carried = 0.0;
            Point previous = raw[0];
            int i = 1;
            while (i < raw.length && output.length < count) {
                Point current = raw[i];
                double d = distance(previous, current);
                if (d > 0.0 && carried + d >= interval) {
                    double t = (interval - carried) / d;
                    Point q = Point(previous.x + t * (current.x - previous.x),
                                    previous.y + t * (current.y - previous.y));
                    output += q;
                    previous = q;
                    carried = 0.0;
                    continue;
                }
                carried += d;
                previous = current;
                i++;
            }
            while (output.length < count) output += raw[raw.length - 1];
            return output;
        }

        private static double distance_at_angle(Point[] candidate, Point[] template, double angle) {
            double ca = Math.cos(angle);
            double sa = Math.sin(angle);
            double total = 0.0;
            for (int i = 0; i < candidate.length; i++) {
                double x = candidate[i].x * ca - candidate[i].y * sa;
                double y = candidate[i].x * sa + candidate[i].y * ca;
                total += Math.hypot(template[i].x - x, template[i].y - y);
            }
            return total / candidate.length;
        }
    }
}
