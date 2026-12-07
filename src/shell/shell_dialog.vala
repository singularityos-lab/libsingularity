using Sit;
using Sit.LayerShell;

namespace Singularity.Shell {

    /**
     * A layer-shell window used as a dialog in the Singularity shell.
     *
     * Positions itself via GTK Layer Shell anchors so it can float above
     * the compositor's normal window stack (e.g. for system dialogs, confirmation prompts,
     * or overlay panels).
     *
     * Three convenience constructors are provided:
     * - `ShellDialog()` - default, no anchors, content drawn on a card
     * - `ShellDialog.anchored()` - explicit anchor combination
     * - `ShellDialog.bottom()` - anchored to the bottom edge with margin
     *
     * Subclass and override `close_dialog()` and `open_dialog()` for custom show/hide behavior.
     */
    public class ShellDialog : Window {
        /** The main content area; append widgets here. */
        public Box content_box { get; private set; }
        /** Whether the surface is anchored to the top edge. */
        public bool anchor_top { get; construct; default = false; }
        /** Whether the surface is anchored to the bottom edge. */
        public bool anchor_bottom { get; construct; default = false; }
        /** Whether the surface is anchored to the left edge. */
        public bool anchor_left { get; construct; default = false; }
        /** Whether the surface is anchored to the right edge. */
        public bool anchor_right { get; construct; default = false; }
        /** Top-edge margin in pixels (applied when `anchor_top` is true). */
        public int margin_top_value { get; construct; default = 0; }
        /** Bottom-edge margin in pixels (applied when `anchor_bottom` is true). */
        public int margin_bottom_value { get; construct; default = 0; }
        /** Left-edge margin in pixels (applied when `anchor_left` is true). */
        public int margin_left_value { get; construct; default = 0; }
        /** Right-edge margin in pixels (applied when `anchor_right` is true). */
        public int margin_right_value { get; construct; default = 0; }
        /**
         * Whether `content_box` is drawn as a card with a background, border
         * and shadow. The plain constructor sets it; full-screen dialogs
         * always draw their content on a card.
         */
        public bool card { get; construct; default = false; }

        private bool overlay_full = false;

        /**
         * Creates a basic shell dialog with no anchors.
         *
         * @param app The owning application, or null.
         */
        public ShellDialog(GLib.Application? app = null) {
            Object(application: app as Sit.Application, card: true);
        }

        /**
         * Creates a shell dialog with explicit anchor settings.
         *
         * @param app    The owning application, or null.
         * @param top    Anchor to top edge.
         * @param bottom Anchor to bottom edge.
         * @param left   Anchor to left edge.
         * @param right  Anchor to right edge.
         */
        public ShellDialog.anchored(GLib.Application? app, bool top, bool bottom, bool left, bool right) {
            Object(
                application: app as Sit.Application,
                anchor_top: top,
                anchor_bottom: bottom,
                anchor_left: left,
                anchor_right: right
            );
        }

        /**
         * Creates a shell dialog anchored to the bottom edge.
         *
         * @param app    The owning application, or null.
         * @param margin Bottom margin in pixels; defaults to 60.
         */
        public ShellDialog.bottom(GLib.Application? app, int margin = 60) {
            Object(
                application: app as Sit.Application,
                anchor_bottom: true,
                margin_bottom_value: margin
            );
        }
        private Sit.Widget[] glass_shapes() {
            if (overlay_full || card) return new Sit.Widget[] { content_box };
            var found = find_card(content_box);
            if (found != null) return new Sit.Widget[] { found };
            return new Sit.Widget[] {};
        }

        private static Sit.Widget? find_card(Sit.Widget widget) {
            for (var child = widget.get_first_child(); child != null; child = child.get_next_sibling()) {
                if (child.has_css_class("dialog-card") || child.has_css_class("power-card")) return child;
                var nested = find_card(child);
                if (nested != null) return nested;
            }
            return null;
        }

        construct {
            init_for_window(this);
            set_layer(this, Sit.LayerShell.Layer.OVERLAY);
            set_keyboard_mode(this, Sit.LayerShell.KeyboardMode.ON_DEMAND);
            set_anchor(this, Sit.LayerShell.Edge.TOP, anchor_top);
            set_anchor(this, Sit.LayerShell.Edge.BOTTOM, anchor_bottom);
            set_anchor(this, Sit.LayerShell.Edge.LEFT, anchor_left);
            set_anchor(this, Sit.LayerShell.Edge.RIGHT, anchor_right);
            if (margin_top_value > 0)
                set_margin(this, Sit.LayerShell.Edge.TOP, margin_top_value);
            if (margin_bottom_value > 0)
                set_margin(this, Sit.LayerShell.Edge.BOTTOM, margin_bottom_value);
            if (margin_left_value > 0)
                set_margin(this, Sit.LayerShell.Edge.LEFT, margin_left_value);
            if (margin_right_value > 0)
                set_margin(this, Sit.LayerShell.Edge.RIGHT, margin_right_value);
            add_css_class("singularity");
            add_css_class("singularity-shell");
            add_css_class("dialog");

            bool full = anchor_top && anchor_bottom && anchor_left && anchor_right;
            overlay_full = full;
            if (full) {
                // -1 = ignore exclusive zones from dock/panel so we cover the full screen
                set_exclusive_zone(this, -1);
                add_css_class("dialog-overlay");
                var outer = new Box(Orientation.VERTICAL, 0);
                outer.add_css_class("dialog-overlay-bg");
                content_box = new Box(Orientation.VERTICAL, 0);
                content_box.add_css_class("dialog-content");
                content_box.hexpand = true;
                content_box.vexpand = true;
                content_box.halign = Align.CENTER;
                content_box.valign = Align.CENTER;
                outer.append(content_box);
                set_child(outer);
            } else {
                content_box = new Box(Orientation.VERTICAL, 0);
                content_box.add_css_class("dialog-content");
                if (card) {
                    content_box.add_css_class("dialog-card");
                    content_box.margin_top = 20;
                    content_box.margin_bottom = 20;
                    content_box.margin_start = 20;
                    content_box.margin_end = 20;
                }
                set_child(content_box);
            }

            Singularity.Style.BackgroundEffect.track(this, glass_shapes);

            var key_controller = new EventControllerKey();
            key_controller.key_pressed.connect((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    close_dialog();
                    return true;
                }
                return false;
            });
            ((Sit.Widget)this).add_controller(key_controller);
        }

        /**
         * Hides the dialog. Override to add custom close behaviour.
         */
        public virtual void close_dialog() {
            hide();
        }

        /**
         * Presents the dialog. Override to add custom show behaviour.
         */
        public virtual void open_dialog() {
            present();
        }
    }
}
