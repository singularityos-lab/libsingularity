namespace Singularity.Pulse {

    public class TrailView : Sit.Widget {
        private const double PADDING = 24.0;
        private const float WIDTH = 7.0f;

        private Stroke? _stroke = null;
        private ulong handler = 0;
        private double fade = 1.0;
        private uint fade_tick = 0;
        private int64 fade_start = 0;
        private int64 fade_duration = 0;

        public Stroke? stroke {
            get { return _stroke; }
            set {
                if (_stroke != null && handler != 0) _stroke.disconnect(handler);
                _stroke = value;
                handler = _stroke != null ? _stroke.updated.connect(on_updated) : 0;
                on_updated();
            }
        }

        public double fit_scale { get; set; default = 1.0; }

        public signal void faded();

        public TrailView() {
            add_css_class("singularity-pulse-trail");
            can_target = false;
        }

        public void fade_out(int duration_ms) {
            stop_fade();
            fade = 1.0;
            fade_duration = int64.max(1, duration_ms) * 1000;
            fade_start = GLib.get_monotonic_time();
            fade_tick = add_tick_callback((w, clock) => {
                double t = (double) (clock.get_frame_time() - fade_start) / fade_duration;
                fade = 1.0 - Math.pow(t.clamp(0.0, 1.0), 2.0);
                queue_draw();
                if (t >= 1.0) {
                    fade_tick = 0;
                    faded();
                    return Source.REMOVE;
                }
                return Source.CONTINUE;
            });
        }

        public void stop_fade() {
            if (fade_tick != 0) {
                remove_tick_callback(fade_tick);
                fade_tick = 0;
            }
            fade = 1.0;
        }

        private void on_updated() {
            remove_css_class("matched");
            remove_css_class("cancelled");
            if (_stroke != null && _stroke.cancelled) {
                add_css_class("cancelled");
            } else if (_stroke != null && _stroke.match != null) {
                add_css_class("matched");
            }
            queue_draw();
        }

        public override void snapshot(Sit.Snapshot snapshot) {
            if (_stroke == null || fade <= 0.0) return;
            Point[] points = _stroke.get_points();
            if (points.length < 2) return;
            double min_x = double.MAX, min_y = double.MAX;
            double max_x = -double.MAX, max_y = -double.MAX;
            foreach (var p in points) {
                min_x = double.min(min_x, p.x);
                min_y = double.min(min_y, p.y);
                max_x = double.max(max_x, p.x);
                max_y = double.max(max_y, p.y);
            }
            double w = get_width();
            double h = get_height();
            double scale = fit_scale;
            double room_x = w - 2.0 * PADDING;
            double room_y = h - 2.0 * PADDING;
            if (max_x - min_x > 0.0) scale = double.min(scale, room_x * fit_scale / (max_x - min_x));
            if (max_y - min_y > 0.0) scale = double.min(scale, room_y * fit_scale / (max_y - min_y));
            if (scale <= 0.0) return;
            double ox = w / 2.0 - (min_x + max_x) / 2.0 * scale;
            double oy = h / 2.0 - (min_y + max_y) / 2.0 * scale;

            Sit.RGBA color = get_color();
            var glow_color = color;
            glow_color.alpha = (float) (color.alpha * 0.22 * fade);
            var glow = new Sit.Stroke(WIDTH * 3.2f);
            glow.set_line_cap(Sit.LineCap.ROUND);
            glow.set_line_join(Sit.LineJoin.ROUND);
            snapshot.append_stroke(build(points, 0, points.length - 1, scale, ox, oy), glow, glow_color);

            var line = new Sit.Stroke(WIDTH);
            line.set_line_cap(Sit.LineCap.BUTT);
            line.set_line_join(Sit.LineJoin.ROUND);
            int pieces = int.min(12, points.length - 1);
            int step = (points.length - 1 + pieces - 1) / pieces;
            for (int start = 0; start < points.length - 1; start += step) {
                int end = int.min(points.length - 1, start + step);
                double head = (double) end / (points.length - 1);
                var piece = color;
                piece.alpha = (float) (color.alpha * (0.30 + 0.70 * head) * fade);
                snapshot.append_stroke(build(points, start, end, scale, ox, oy), line, piece);
            }

            var tip = color;
            tip.alpha = (float) (color.alpha * fade);
            var last = points[points.length - 1];
            var dot = new Sit.PathBuilder();
            dot.add_circle({ (float) (ox + last.x * scale), (float) (oy + last.y * scale) }, WIDTH * 0.9f);
            snapshot.append_fill(dot.to_path(), Sit.FillRule.WINDING, tip);
        }

        private static Sit.Path build(Point[] points, int start, int end, double scale, double ox, double oy) {
            var builder = new Sit.PathBuilder();
            float px = (float) (ox + points[start].x * scale);
            float py = (float) (oy + points[start].y * scale);
            builder.move_to(px, py);
            for (int i = start + 1; i <= end; i++) {
                float cx = (float) (ox + points[i].x * scale);
                float cy = (float) (oy + points[i].y * scale);
                if (i == end) {
                    builder.quad_to(px, py, cx, cy);
                } else {
                    builder.quad_to(px, py, (px + cx) / 2.0f, (py + cy) / 2.0f);
                }
                px = cx;
                py = cy;
            }
            return builder.to_path();
        }
    }
}
