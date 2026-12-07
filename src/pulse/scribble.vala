namespace Singularity.Pulse {

    public class ScribbleDetector : Object {
        public const int REVERSALS = 4;
        public const double SEGMENT = 22.0;
        public const int64 WINDOW_MS = 900;

        private AxisTracker x_axis = new AxisTracker();
        private AxisTracker y_axis = new AxisTracker();

        public void reset() {
            x_axis.reset();
            y_axis.reset();
        }

        public bool feed(double x, double y, int64 time_ms) {
            bool horizontal = x_axis.feed(x, time_ms);
            bool vertical = y_axis.feed(y, time_ms);
            return horizontal || vertical;
        }

        private class AxisTracker {
            private bool started = false;
            private double anchor;
            private double extreme;
            private int direction = 0;
            private int64[] reversals = {};

            public void reset() {
                started = false;
                direction = 0;
                reversals = {};
            }

            public bool feed(double value, int64 time_ms) {
                if (!started) {
                    started = true;
                    anchor = value;
                    extreme = value;
                    return false;
                }
                if (direction == 0) {
                    if (Math.fabs(value - anchor) >= SEGMENT) {
                        direction = value > anchor ? 1 : -1;
                        extreme = value;
                    }
                    return false;
                }
                if ((direction > 0 && value > extreme) || (direction < 0 && value < extreme)) {
                    extreme = value;
                    return false;
                }
                if (Math.fabs(extreme - value) < SEGMENT || Math.fabs(extreme - anchor) < SEGMENT) {
                    return false;
                }
                anchor = extreme;
                extreme = value;
                direction = -direction;
                int64[] kept = {};
                foreach (var t in reversals) {
                    if (time_ms - t <= WINDOW_MS) kept += t;
                }
                kept += time_ms;
                reversals = kept;
                return reversals.length >= REVERSALS;
            }
        }
    }
}
