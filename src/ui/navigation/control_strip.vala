namespace Singularity.Widgets {

    public class ControlStrip : Sit.Box {

        public ControlStrip (int top = 4, int bottom = 4) {
            GLib.Object (orientation: Sit.Orientation.HORIZONTAL, spacing: 6);
            add_css_class ("sx-control-strip");
            margin_start = 10;
            margin_end = 10;
            margin_top = top;
            margin_bottom = bottom;
        }

        public Sit.Button add_icon_button (string icon_name, string tooltip, Sit.Box? into = null) {
            var b = new Sit.Button.from_icon_name (icon_name);
            b.tooltip_text = tooltip;
            b.add_css_class ("flat");
            b.update_property (Sit.AccessibleProperty.LABEL, tooltip, -1);
            b.valign = Sit.Align.CENTER;
            (into ?? this).append (b);
            return b;
        }

        public Sit.Button add_text_button (string label, string? tooltip = null) {
            var b = new Sit.Button.with_label (label);
            b.add_css_class ("flat");
            b.valign = Sit.Align.CENTER;
            if (tooltip != null) b.tooltip_text = tooltip;
            append (b);
            return b;
        }

        public Sit.ToggleButton add_icon_toggle (string icon_name, string tooltip, Sit.Box? into = null) {
            var b = new Sit.ToggleButton ();
            b.icon_name = icon_name;
            b.tooltip_text = tooltip;
            b.add_css_class ("flat");
            b.update_property (Sit.AccessibleProperty.LABEL, tooltip, -1);
            b.valign = Sit.Align.CENTER;
            (into ?? this).append (b);
            return b;
        }

        public Sit.ToggleButton add_text_toggle (string label, string? tooltip = null) {
            var b = new Sit.ToggleButton.with_label (label);
            b.add_css_class ("flat");
            b.valign = Sit.Align.CENTER;
            if (tooltip != null) b.tooltip_text = tooltip;
            append (b);
            return b;
        }

        public Sit.MenuButton add_icon_menu (string icon_name, string tooltip, GLib.MenuModel menu, Sit.Box? into = null) {
            var b = new Sit.MenuButton ();
            b.icon_name = icon_name;
            b.tooltip_text = tooltip;
            b.menu_model = menu;
            b.has_frame = false;
            b.update_property (Sit.AccessibleProperty.LABEL, tooltip, -1);
            b.popover.add_css_class ("singularity-app-menu");
            b.valign = Sit.Align.CENTER;
            (into ?? this).append (b);
            return b;
        }

        public Sit.Box add_group () {
            var box = new Sit.Box (Sit.Orientation.HORIZONTAL, 0);
            box.add_css_class ("linked");
            box.valign = Sit.Align.CENTER;
            append (box);
            return box;
        }

        public void add_separator () {
            var sep = new Sit.Separator (Sit.Orientation.VERTICAL);
            sep.add_css_class ("sx-control-strip-sep");
            append (sep);
        }

        public Sit.Label add_numeric_label () {
            var l = new Sit.Label ("");
            l.add_css_class ("numeric");
            append (l);
            return l;
        }

        public void add_spacer () {
            var spacer = new Sit.Box (Sit.Orientation.HORIZONTAL, 0);
            spacer.hexpand = true;
            append (spacer);
        }
    }
}
