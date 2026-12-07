using Sit;

namespace Singularity.Widgets {

    /**
     * Two areas, one above the other, that follow the fold of a clamshell.
     *
     * While a horizontal hinge crosses the window, `top` takes the half above
     * the fold and `bottom` the half below it. Otherwise `bottom` keeps its
     * natural height at the bottom edge, stacked under `top`, or laid over
     * it when `overlay_bottom` is set, as playback controls usually are.
     */
    public class HingeSplit : Widget {
        private Widget? _top = null;
        private Widget? _bottom = null;
        private ulong fold_handler = 0;
        private uint notify_source = 0;

        public bool overlay_bottom { get; set; default = false; }
        public bool tabletop { get; private set; default = false; }

        public Widget? top {
            get { return _top; }
            set { swap(ref _top, value, false); }
        }

        public Widget? bottom {
            get { return _bottom; }
            set { swap(ref _bottom, value, true); }
        }

        construct {
            fold_handler = Fold.get_default().changed.connect(() => queue_resize());
            notify["overlay-bottom"].connect(() => queue_resize());
        }

        private void swap(ref Widget? slot, Widget? child, bool above) {
            if (slot == child) return;
            if (slot != null) slot.unparent();
            slot = child;
            if (child == null) return;
            if (above || _bottom == null) child.set_parent(this);
            else child.insert_before(this, _bottom);
            queue_resize();
        }

        public override SizeRequestMode get_request_mode() {
            return SizeRequestMode.HEIGHT_FOR_WIDTH;
        }

        public override void measure(Orientation orientation, int for_size, out int minimum, out int natural,
                out int minimum_baseline, out int natural_baseline) {
            minimum = 0;
            natural = 0;
            minimum_baseline = -1;
            natural_baseline = -1;
            int tmin = 0, tnat = 0, bmin = 0, bnat = 0, ignored;
            if (_top != null && _top.visible) _top.measure(orientation, for_size, out tmin, out tnat, out ignored, out ignored);
            if (_bottom != null && _bottom.visible) _bottom.measure(orientation, for_size, out bmin, out bnat, out ignored, out ignored);
            if (orientation == Orientation.HORIZONTAL || overlay_bottom) {
                minimum = int.max(tmin, bmin);
                natural = int.max(tnat, bnat);
                return;
            }
            minimum = tmin + bmin;
            natural = tnat + bnat;
        }

        public static void split(int height, int bottom_natural, bool overlay, bool on_fold, int fold_at,
                out int top_height, out int bottom_y, out int bottom_height) {
            if (on_fold) {
                top_height = fold_at;
                bottom_y = fold_at;
                bottom_height = height - fold_at;
                return;
            }
            bottom_height = int.min(bottom_natural, height);
            bottom_y = height - bottom_height;
            top_height = overlay ? height : bottom_y;
        }

        public override void size_allocate(int width, int height, int baseline) {
            bool has_bottom = _bottom != null && _bottom.visible;
            int at = 0;
            bool on_fold = has_bottom && Fold.get_default().tabletop(this, out at);
            int bmin = 0, bnat = 0, ignored;
            if (has_bottom) _bottom.measure(Orientation.VERTICAL, width, out bmin, out bnat, out ignored, out ignored);
            int top_height, bottom_y, bottom_height;
            split(height, has_bottom ? int.max(bmin, bnat) : 0, overlay_bottom, on_fold, at,
                out top_height, out bottom_y, out bottom_height);
            if (_top != null && _top.visible) _top.allocate(width, top_height, -1, null);
            if (has_bottom) {
                var shift = new Gsk.Transform().translate(Graphene.Point() { x = 0, y = bottom_y });
                _bottom.allocate(width, bottom_height, -1, shift);
            }
            if (on_fold != tabletop && notify_source == 0) {
                notify_source = Idle.add(() => {
                    notify_source = 0;
                    int again;
                    bool now = _bottom != null && _bottom.visible && Fold.get_default().tabletop(this, out again);
                    if (now != tabletop) tabletop = now;
                    return Source.REMOVE;
                });
            }
        }

        public override void dispose() {
            if (fold_handler != 0) Fold.get_default().disconnect(fold_handler);
            fold_handler = 0;
            if (notify_source != 0) Source.remove(notify_source);
            notify_source = 0;
            if (_top != null) _top.unparent();
            if (_bottom != null) _bottom.unparent();
            _top = null;
            _bottom = null;
            base.dispose();
        }
    }
}
