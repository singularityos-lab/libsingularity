namespace Singularity.Animation {

    /**
     * A keyboard focus ring that moves from control to control.
     *
     * When focus moves with the keyboard the ring slides and resizes from the
     * previous control to the new one over SMALL with the standard curve,
     * instead of jumping. It lives in an overlay on top of the window
     * content, never takes input, hides the control's own outline while it
     * surrounds it and fades out when focus stops being visible. With
     * Reduced Motion it jumps.
     */
    public class FocusRing : Sit.Widget {

        public const float WIDTH = 2.0f;
        public const float GAP = 2.0f;
        public const string RINGED_CLASS = "singularity-focus-ringed";
        public const string TARGET_KEY = "singularity-focus-ring-target";

        private unowned Sit.Window? _window = null;
        private Sit.Widget? _target = null;
        private Graphene.Rect _from = Graphene.Rect();
        private Graphene.Rect _to = Graphene.Rect();
        private Graphene.Rect _current = Graphene.Rect();
        private double _progress = 1.0;
        private double _alpha = 0.0;
        private bool _shown = false;
        private TimedAnimation? _move = null;
        private uint _tick_id = 0;

        static construct {
            set_css_name("focusring");
        }

        public FocusRing() {
            Object();
        }

        construct {
            can_target = false;
            can_focus = false;
            hexpand = true;
            vexpand = true;
            add_css_class("singularity-focus-ring");
        }

        public Sit.Widget? target {
            get { return _target; }
        }

        public bool shown {
            get { return _shown; }
        }

        public Graphene.Rect current_rect {
            get { return _current; }
        }

        public static FocusRing install(Sit.Window window, Sit.Overlay overlay) {
            var ring = new FocusRing();
            ring._window = window;
            overlay.add_overlay(ring);
            overlay.set_measure_overlay(ring, false);
            window.notify["focus-widget"].connect(() => {
                ring._retries = 0;
                ring.refresh();
            });
            window.notify["focus-visible"].connect(ring.refresh);
            window.notify["is-active"].connect(ring.refresh);
            window.add_css_class("singularity-focus-ring-motion");
            return ring;
        }

        public static Sit.Widget ring_target(Sit.Widget focus) {
            var custom = focus.get_data<Sit.Widget>(TARGET_KEY);
            if (custom != null && custom.get_mapped()) return custom;
            var parent = focus.get_parent();
            if (focus is Sit.Text && parent != null
                    && (parent is Sit.Entry || parent is Sit.SearchEntry || parent is Sit.PasswordEntry
                        || parent is Sit.SpinButton)) {
                return parent;
            }
            return focus;
        }

        public void refresh() {
            var window = _window;
            var focus = window != null ? window.get_focus() : null;
            bool want = window != null && window.is_active && window.focus_visible && focus != null
                && focus.get_mapped() && focus.get_native() == get_native();
            if (!want) {
                set_target(null);
                hide_ring();
                return;
            }
            var target = ring_target(focus);
            if (Singularity.Focus.is_covered(focus, window)) {
                set_target(null);
                hide_ring();
                return;
            }
            Graphene.Rect bounds;
            double area = (double) get_width() * get_height();
            if (!measure_target(target, out bounds)) {
                set_target(null);
                hide_ring();
                retry_when_laid_out();
                return;
            }
            if (area > 0 && bounds.size.width * bounds.size.height > area * 0.5) {
                set_target(null);
                hide_ring();
                return;
            }
            _retries = 0;
            set_target(target);
            if (!_shown) {
                _shown = true;
                _current = bounds;
                _from = bounds;
                _to = bounds;
                _progress = 1.0;
                ensure_tick();
                Singularity.Motion.tween(this, "ring-alpha", 1.0,
                    Singularity.Motion.Duration.MICRO, Singularity.Motion.Curve.LINEAR);
                queue_draw();
                return;
            }
            _from = _current;
            _to = bounds;
            _progress = 0.0;
            if (_move != null && _move.state == AnimationState.PLAYING) _move.reset();
            _move = new TimedAnimation.with_curve(this, 0.0, 1.0,
                Singularity.Motion.Duration.SMALL, Singularity.Motion.Curve.STANDARD);
            _move.set_sink((value) => {
                _progress = value;
                _current = interpolate(_from, _to, value);
                queue_draw();
            });
            _move.play();
            ensure_tick();
        }

        public double ring_alpha {
            get { return _alpha; }
            set {
                _alpha = value;
                queue_draw();
            }
        }

        public override void measure(Sit.Orientation orientation, int for_size,
                                     out int minimum, out int natural,
                                     out int minimum_baseline, out int natural_baseline) {
            minimum = 0;
            natural = 0;
            minimum_baseline = -1;
            natural_baseline = -1;
        }

        private void hide_ring() {
            if (!_shown) return;
            _shown = false;
            var fade = Singularity.Motion.tween(this, "ring-alpha", 0.0,
                Singularity.Motion.Duration.MICRO, Singularity.Motion.Curve.LINEAR);
            fade.done.connect(() => {
                if (!_shown) stop_tick();
            });
        }

        private void set_target(Sit.Widget? target) {
            if (_target == target) return;
            if (_target != null) _target.remove_css_class(RINGED_CLASS);
            _target = target;
            if (_target != null) _target.add_css_class(RINGED_CLASS);
        }

        private bool measure_target(Sit.Widget target, out Graphene.Rect bounds) {
            bounds = Graphene.Rect();
            if (!target.compute_bounds(this, out bounds)) return false;
            return bounds.get_width() > 0 && bounds.get_height() > 0;
        }

        public static Graphene.Rect interpolate(Graphene.Rect from, Graphene.Rect to, double t) {
            var result = Graphene.Rect();
            result.init(
                (float) (from.get_x() + (to.get_x() - from.get_x()) * t),
                (float) (from.get_y() + (to.get_y() - from.get_y()) * t),
                (float) (from.get_width() + (to.get_width() - from.get_width()) * t),
                (float) (from.get_height() + (to.get_height() - from.get_height()) * t));
            return result;
        }

        private const int MAX_RETRIES = 60;
        private uint _retry_id = 0;
        private int _retries = 0;

        private void retry_when_laid_out() {
            if (_retry_id != 0 || _retries >= MAX_RETRIES) return;
            _retries++;
            _retry_id = add_tick_callback(() => {
                _retry_id = 0;
                refresh();
                return false;
            });
        }

        private void ensure_tick() {
            if (_tick_id != 0) return;
            _tick_id = add_tick_callback(() => {
                follow();
                return true;
            });
        }

        private void stop_tick() {
            if (_tick_id == 0) return;
            remove_tick_callback(_tick_id);
            _tick_id = 0;
        }

        private void follow() {
            if (!_shown || _target == null) return;
            if (_window != null && Singularity.Focus.is_covered(_target, _window)) {
                set_target(null);
                hide_ring();
                return;
            }
            Graphene.Rect bounds;
            if (!measure_target(_target, out bounds)) return;
            if (bounds.equal(_to)) return;
            _to = bounds;
            if (_progress >= 1.0) _current = bounds;
            else _current = interpolate(_from, _to, _progress);
            queue_draw();
        }

        private float radius_for(Graphene.Rect rect) {
            float half = float.min(rect.get_width(), rect.get_height()) / 2.0f;
            if (_target != null && (_target.has_css_class("circular") || _target.has_css_class("pill") || _target.has_css_class("round")
                    || _target is Sit.Switch)) {
                return half + GAP;
            }
            return float.min(10.0f, half + GAP);
        }

        public override void snapshot(Sit.Snapshot snapshot) {
            if (_alpha <= 0.0) return;
            var rect = Graphene.Rect();
            rect.init(_current.get_x() - GAP - WIDTH, _current.get_y() - GAP - WIDTH,
                _current.get_width() + 2 * (GAP + WIDTH), _current.get_height() + 2 * (GAP + WIDTH));
            var rounded = Sit.RoundedRect();
            rounded.init_from_rect(rect, radius_for(rect));
            var color = Sit.RGBA();
            if (!color.parse(Singularity.Style.StyleManager.get_default().accent_hex)) color.parse(Singularity.Style.Palette.ACCENT);
            color.alpha = (float) (0.75 * _alpha);
            float[] widths = { WIDTH, WIDTH, WIDTH, WIDTH };
            Sit.RGBA[] colors = { color, color, color, color };
            snapshot.append_border(rounded, widths, colors);
        }
    }
}
