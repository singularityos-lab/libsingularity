using Sit;

namespace Singularity.Widgets {

    /**
     * A simple screenshot carousel widget.
     *
     * Shows one screenshot at a time with prev/next navigation and dot
     * indicators. Image loading is intentionally delegated to the caller:
     * create the widget with the screenshot URL array (used only for count
     * and ordering), then call `set_image()` as each texture becomes available.
     */
    public class ScreenshotCarousel : Sit.Box {

        private Sit.Picture    _picture;
        private Sit.Spinner    _spinner;
        private Sit.Button     _prev;
        private Sit.Button     _next;
        private Sit.Box        _dots_box;
        private Sit.Widget[]   _dot_widgets;

        private Sit.Paintable?[] _images;
        private int _current = 0;
        private ImageViewer? _viewer = null;

        public int count { get; private set; }

        public ScreenshotCarousel (string[] urls) {
            Object (orientation: Sit.Orientation.VERTICAL, spacing: 8);

            count   = urls.length;
            _images = new Sit.Paintable?[count];

            if (count == 0) {
                visible = false;
                return;
            }

            // -- Image area ------------------------------------------------
            var frame = new Sit.Frame (null);
            frame.add_css_class ("screenshot-carousel-frame");
            frame.hexpand = true;
            frame.height_request = 300;

            var overlay = new Sit.Overlay ();
            frame.set_child (overlay);

            _spinner = new Sit.Spinner ();
            _spinner.spinning = true;
            _spinner.halign   = Sit.Align.CENTER;
            _spinner.valign   = Sit.Align.CENTER;
            _spinner.set_size_request (32, 32);
            overlay.set_child (_spinner);

            _picture = new Sit.Picture ();
            _picture.content_fit = Sit.ContentFit.CONTAIN;
            _picture.hexpand     = true;
            _picture.vexpand     = true;
            _picture.visible     = false;
            overlay.add_overlay (_picture);
            _picture.set_cursor_from_name ("zoom-in");
            var open_click = new Sit.GestureClick ();
            open_click.released.connect (() => open_viewer ());
            _picture.add_controller (open_click);

            var expand = new Sit.Button.from_icon_name ("view-fullscreen-symbolic");
            expand.add_css_class ("screenshot-carousel-nav");
            expand.add_css_class ("circular");
            expand.tooltip_text = _("View Full Screen");
            expand.halign = Sit.Align.END;
            expand.valign = Sit.Align.START;
            expand.margin_top = 8;
            expand.margin_end = 8;
            expand.clicked.connect (() => open_viewer ());
            overlay.add_overlay (expand);

            if (count > 1) {
                _prev = make_nav_button ("go-previous-symbolic", Sit.Align.START);
                _next = make_nav_button ("go-next-symbolic",     Sit.Align.END);
                overlay.add_overlay (_prev);
                overlay.add_overlay (_next);

                _prev.clicked.connect (() => navigate (-1));
                _next.clicked.connect (() => navigate (1));
            }

            append (frame);

            // -- Dot indicators --------------------------------------------
            if (count > 1) {
                _dots_box = new Sit.Box (Sit.Orientation.HORIZONTAL, 6);
                _dots_box.halign = Sit.Align.CENTER;
                _dot_widgets = new Sit.Widget[count];

                for (int i = 0; i < count; i++) {
                    var dot = new Sit.Label ("");
                    dot.add_css_class ("carousel-dot");
                    _dots_box.append (dot);
                    _dot_widgets[i] = dot;
                }
                update_dots ();
                append (_dots_box);
            }
        }

        /** Provide a loaded texture for slot @index. */
        public void set_image (int index, Sit.Paintable paintable) {
            if (index < 0 || index >= count) return;
            _images[index] = paintable;
            if (index == _current)
                show_current ();
            if (_viewer != null)
                _viewer.set_image (index, paintable);
        }

        /** Opens the current screenshot in a full screen viewer. */
        public void open_viewer () {
            if (count == 0) return;
            _viewer = new ImageViewer (get_root () as Sit.Window, _images, _current);
            _viewer.close_request.connect (() => {
                _viewer = null;
                return false;
            });
            _viewer.fullscreen ();
            _viewer.present ();
        }

        // -- Private helpers -----------------------------------------------

        private Sit.Button make_nav_button (string icon, Sit.Align align) {
            var btn = new Sit.Button.from_icon_name (icon);
            btn.add_css_class ("screenshot-carousel-nav");
            btn.add_css_class ("circular");
            btn.halign = align;
            btn.valign = Sit.Align.CENTER;
            btn.margin_start = 8;
            btn.margin_end   = 8;
            return btn;
        }

        private void navigate (int delta) {
            _current = (_current + delta + count) % count;
            show_current ();
            update_dots ();
            update_nav_sensitivity ();
        }

        private void show_current () {
            var p = _images[_current];
            if (p != null) {
                _picture.set_paintable (p);
                _picture.visible  = true;
                _spinner.spinning = false;
                _spinner.visible  = false;
            } else {
                _picture.visible  = false;
                _spinner.spinning = true;
                _spinner.visible  = true;
            }
        }

        private void update_dots () {
            if (_dot_widgets == null) return;
            for (int i = 0; i < count; i++) {
                if (i == _current)
                    _dot_widgets[i].add_css_class ("active");
                else
                    _dot_widgets[i].remove_css_class ("active");
            }
        }

        private void update_nav_sensitivity () {
            // Navigation is circular, so always sensitive when count > 1.
            // Override here if you want a non-wrapping carousel.
        }
    }
}
