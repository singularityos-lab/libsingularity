using Sit;

namespace Singularity.Widgets {

    public class SpatialFocus : Object {
        private const double MAJOR_WEIGHT = 13.0;
        private const double MISALIGNED = 1e12;

        public Widget root { get; construct; }
        public bool wrap_horizontal { get; set; default = false; }

        public signal void moved(Widget from, Widget to, DirectionType direction);

        private EventControllerKey _keys;

        public SpatialFocus(Widget root) {
            Object(root: root);
        }

        construct {
            _keys = new EventControllerKey();
            _keys.propagation_phase = PropagationPhase.CAPTURE;
            _keys.key_pressed.connect(on_key);
            root.add_controller(_keys);
            root.set_data<SpatialFocus>("singularity-spatial-focus", this);
        }

        public static SpatialFocus attach(Widget root) {
            var existing = root.get_data<SpatialFocus>("singularity-spatial-focus");
            if (existing != null) return existing;
            return new SpatialFocus(root);
        }

        public static DirectionType? direction_for(uint keyval) {
            switch (keyval) {
                case Sit.Key.Up:
                case Sit.Key.KP_Up:
                    return DirectionType.UP;
                case Sit.Key.Down:
                case Sit.Key.KP_Down:
                    return DirectionType.DOWN;
                case Sit.Key.Left:
                case Sit.Key.KP_Left:
                    return DirectionType.LEFT;
                case Sit.Key.Right:
                case Sit.Key.KP_Right:
                    return DirectionType.RIGHT;
                default:
                    return null;
            }
        }

        private bool on_key(uint keyval, uint code, Sit.ModifierType state) {
            if ((state & (Sit.ModifierType.CONTROL_MASK | Sit.ModifierType.ALT_MASK | Sit.ModifierType.SUPER_MASK)) != 0) return false;
            DirectionType? direction = direction_for(keyval);
            if (direction == null) return false;
            var focus = current_focus();
            if (focus == null) return false;
            if (keeps_arrows(focus, direction)) return false;
            return move(direction);
        }

        public bool move(DirectionType direction) {
            var focus = current_focus();
            if (focus == null) return false;
            var target = find(focus, direction);
            if (target == null) return false;
            if (!target.grab_focus()) return false;
            moved(focus, target, direction);
            return true;
        }

        public Widget? find(Widget from, DirectionType direction) {
            Graphene.Rect origin;
            if (!from.compute_bounds(root, out origin)) return null;
            var candidates = new GenericArray<Widget>();
            collect(root, from, candidates);
            Widget? best = pick(origin, candidates, direction);
            if (best != null || !wrap_horizontal) return best;
            if (direction != DirectionType.LEFT && direction != DirectionType.RIGHT) return null;
            return wrap(origin, candidates, direction);
        }

        private Widget? current_focus() {
            var native = root.get_root();
            if (native == null) return null;
            var focus = native.get_focus();
            if (focus == null || !focus.is_ancestor(root)) return null;
            return focus;
        }

        private static bool keeps_arrows(Widget focus, DirectionType direction) {
            bool horizontal = direction == DirectionType.LEFT || direction == DirectionType.RIGHT;
            for (Widget? w = focus; w != null; w = w.get_parent()) {
                if (w is Editable || w is TextView) return horizontal || w is TextView;
                if (w is Range || w is SpinButton) return true;
                if (w is Popover) return true;
            }
            return false;
        }

        private static bool usable(Widget w) {
            return w.get_mapped() && w.get_visible() && w.is_sensitive() && w.get_child_visible();
        }

        private void collect(Widget parent, Widget from, GenericArray<Widget> out_list) {
            for (var child = parent.get_first_child(); child != null; child = child.get_next_sibling()) {
                if (!usable(child) || child is Popover || child is Native) continue;
                if (child.focusable && child.can_focus && child != from && !from.is_ancestor(child)
                        && !has_focusable_descendant(child)) {
                    out_list.add(child);
                    continue;
                }
                if (child == from || !child.can_focus) continue;
                collect(child, from, out_list);
            }
        }

        private static bool has_focusable_descendant(Widget parent) {
            for (var child = parent.get_first_child(); child != null; child = child.get_next_sibling()) {
                if (!usable(child) || child is Popover || child is Native || !child.can_focus) continue;
                if (child.focusable) return true;
                if (has_focusable_descendant(child)) return true;
            }
            return false;
        }

        private Widget? pick(Graphene.Rect origin, GenericArray<Widget> candidates, DirectionType direction) {
            Widget? best = null;
            double best_score = double.MAX;
            foreach (var w in candidates) {
                Graphene.Rect r;
                if (!w.compute_bounds(root, out r) || r.size.width <= 0 || r.size.height <= 0) continue;
                double score;
                if (!score_for(origin, r, direction, out score)) continue;
                if (score < best_score) {
                    best_score = score;
                    best = w;
                }
            }
            return best;
        }

        private Widget? wrap(Graphene.Rect origin, GenericArray<Widget> candidates, DirectionType direction) {
            Widget? best = null;
            double best_x = direction == DirectionType.RIGHT ? double.MAX : -double.MAX;
            double best_dy = double.MAX;
            double cy = origin.origin.y + origin.size.height / 2;
            foreach (var w in candidates) {
                Graphene.Rect r;
                if (!w.compute_bounds(root, out r)) continue;
                if (r.origin.y + r.size.height <= origin.origin.y || r.origin.y >= origin.origin.y + origin.size.height) continue;
                double dy = Math.fabs(r.origin.y + r.size.height / 2 - cy);
                double x = r.origin.x;
                bool better = direction == DirectionType.RIGHT ? x < best_x : x > best_x;
                if (better || (x == best_x && dy < best_dy)) {
                    best = w;
                    best_x = x;
                    best_dy = dy;
                }
            }
            return best;
        }

        public static bool score_for(Graphene.Rect from, Graphene.Rect to, DirectionType direction, out double score) {
            score = 0;
            double fl = from.origin.x, ft = from.origin.y;
            double fr = fl + from.size.width, fb = ft + from.size.height;
            double tl = to.origin.x, tt = to.origin.y;
            double tr = tl + to.size.width, tb = tt + to.size.height;
            const double SLACK = 1.0;
            double major;
            double minor;
            switch (direction) {
                case DirectionType.RIGHT:
                    if (tl < fr - SLACK && (tl + tr) / 2 <= (fl + fr) / 2) return false;
                    if (tr <= fr) return false;
                    major = double.max(0, tl - fr);
                    minor = overlap_gap(ft, fb, tt, tb);
                    break;
                case DirectionType.LEFT:
                    if (tr > fl + SLACK && (tl + tr) / 2 >= (fl + fr) / 2) return false;
                    if (tl >= fl) return false;
                    major = double.max(0, fl - tr);
                    minor = overlap_gap(ft, fb, tt, tb);
                    break;
                case DirectionType.DOWN:
                    if (tt < fb - SLACK && (tt + tb) / 2 <= (ft + fb) / 2) return false;
                    if (tb <= fb) return false;
                    major = double.max(0, tt - fb);
                    minor = overlap_gap(fl, fr, tl, tr);
                    break;
                case DirectionType.UP:
                    if (tb > ft + SLACK && (tt + tb) / 2 >= (ft + fb) / 2) return false;
                    if (tt >= ft) return false;
                    major = double.max(0, ft - tb);
                    minor = overlap_gap(fl, fr, tl, tr);
                    break;
                default:
                    return false;
            }
            bool vertical = direction == DirectionType.UP || direction == DirectionType.DOWN;
            bool aligned = vertical ? (tr > fl && tl < fr) : (tb > ft && tt < fb);
            score = MAJOR_WEIGHT * major * major + minor * minor + (aligned ? 0 : MISALIGNED);
            return true;
        }

        private static double overlap_gap(double a0, double a1, double b0, double b1) {
            if (b1 > a0 && b0 < a1) {
                double ca = (a0 + a1) / 2, cb = (b0 + b1) / 2;
                return Math.fabs(ca - cb) * 0.25;
            }
            if (b1 <= a0) return a0 - b1 + Math.fabs((a0 + a1) / 2 - (b0 + b1) / 2);
            return b0 - a1 + Math.fabs((a0 + a1) / 2 - (b0 + b1) / 2);
        }
    }
}
