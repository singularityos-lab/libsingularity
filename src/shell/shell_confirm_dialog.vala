using Gtk;

namespace Singularity.Shell {

    public class ShellConfirmDialog : ShellDialog {
        public signal void response (Singularity.Widgets.ConfirmDialog.Response r);

        private Box _custom_area;
        private Label _title_label;
        private Label _desc_label;
        private Button _primary_btn;
        private Button _secondary_btn;
        private Button _cancel_btn;
        private bool _responded = false;
        private Singularity.Animation.TimedAnimation? _anim = null;

        public bool closes_on_primary { get; set; default = true; }

        public bool closes_on_response { get; set; default = true; }

        public ShellConfirmDialog (Gtk.Application? app,
                                   string title,
                                   string? icon_name,
                                   string? description,
                                   string primary_label,
                                   Singularity.Widgets.ConfirmDialog.ActionStyle primary_style = Singularity.Widgets.ConfirmDialog.ActionStyle.DEFAULT) {
            Object (
                application: app,
                anchor_top: true,
                anchor_bottom: true,
                anchor_left: true,
                anchor_right: true
            );
            add_css_class ("power-confirm-dialog");

            var box = new Box (Orientation.VERTICAL, 12);
            box.halign = Align.CENTER;
            box.valign = Align.CENTER;
            box.add_css_class ("power-card");
            box.add_css_class ("shell-card");
            content_box.append (box);

            var header = new Box (Orientation.HORIZONTAL, 12);
            box.append (header);

            if (icon_name != null) {
                string shown = Singularity.Widgets.large_icon_name (icon_name);
                var icon = new Image.from_icon_name (shown);
                icon.pixel_size = 40;
                icon.valign = Align.CENTER;
                Singularity.Animation.IconMotion.play_when_shown (icon);
                if (shown.has_suffix ("-symbolic")) icon.add_css_class ("dim-label");
                header.append (icon);
            }

            var text = new Box (Orientation.VERTICAL, 2);
            text.valign = Align.CENTER;
            text.hexpand = true;
            header.append (text);

            _title_label = new Label (title);
            _title_label.add_css_class ("shell-card-title");
            _title_label.wrap = true;
            _title_label.max_width_chars = 36;
            _title_label.xalign = 0;
            text.append (_title_label);

            _desc_label = new Label (description ?? "");
            _desc_label.add_css_class ("shell-card-body");
            _desc_label.wrap = true;
            _desc_label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            _desc_label.max_width_chars = 40;
            _desc_label.xalign = 0;
            _desc_label.visible = description != null && description != "";
            text.append (_desc_label);

            _custom_area = new Box (Orientation.VERTICAL, 8);
            box.append (_custom_area);

            var btn_row = new Box (Orientation.HORIZONTAL, 8);
            btn_row.homogeneous = true;
            btn_row.add_css_class ("shell-card-actions");
            box.append (btn_row);

            _cancel_btn = pill (_("Cancel"));
            _cancel_btn.clicked.connect (() => respond (Singularity.Widgets.ConfirmDialog.Response.CANCEL));
            btn_row.append (_cancel_btn);

            _secondary_btn = pill ("");
            _secondary_btn.visible = false;
            _secondary_btn.clicked.connect (() => respond (Singularity.Widgets.ConfirmDialog.Response.SECONDARY));
            btn_row.append (_secondary_btn);

            _primary_btn = pill (primary_label);
            style_button (_primary_btn, primary_style);
            _primary_btn.clicked.connect (() => respond (Singularity.Widgets.ConfirmDialog.Response.PRIMARY));
            btn_row.append (_primary_btn);

            close_request.connect (() => {
                if (!_responded) {
                    _responded = true;
                    response (Singularity.Widgets.ConfirmDialog.Response.CANCEL);
                }
                return false;
            });

            hide ();
        }

        private static Button pill (string label) {
            var button = new Button.with_label (label);
            button.add_css_class ("pill");
            button.hexpand = true;
            return button;
        }

        public Button add_option (string title, string? subtitle = null) {
            var button = new Button ();
            button.add_css_class ("shell-card-option");
            var labels = new Box (Orientation.VERTICAL, 0);
            labels.valign = Align.CENTER;
            var title_label = new Label (title);
            title_label.add_css_class ("tile-title");
            title_label.xalign = 0;
            labels.append (title_label);
            if (subtitle != null && subtitle != "") {
                var subtitle_label = new Label (subtitle);
                subtitle_label.add_css_class ("tile-subtitle");
                subtitle_label.xalign = 0;
                labels.append (subtitle_label);
            }
            button.child = labels;
            _custom_area.append (button);
            return button;
        }

        private static void style_button (Button button, Singularity.Widgets.ConfirmDialog.ActionStyle style) {
            if (style == Singularity.Widgets.ConfirmDialog.ActionStyle.SUGGESTED) button.add_css_class ("suggested-action");
            else if (style == Singularity.Widgets.ConfirmDialog.ActionStyle.DESTRUCTIVE) button.add_css_class ("destructive-action");
        }

        public bool has_cancel {
            get { return _cancel_btn.visible; }
            set { _cancel_btn.visible = value; }
        }

        public string heading {
            get { return _title_label.label; }
            set { _title_label.label = value; }
        }

        public string body {
            get { return _desc_label.label; }
            set {
                _desc_label.label = value;
                _desc_label.visible = value != "";
            }
        }

        public Button primary_button {
            get { return _primary_btn; }
        }

        public Button cancel_button {
            get { return _cancel_btn; }
        }

        public Box custom_area {
            get { return _custom_area; }
        }

        public bool primary_sensitive {
            get { return _primary_btn.sensitive; }
            set { _primary_btn.sensitive = value; }
        }

        public void focus_primary () {
            _primary_btn.grab_focus ();
        }

        public void activate_primary () {
            if (_primary_btn.sensitive) _primary_btn.activate ();
        }

        public void set_secondary (string label, Singularity.Widgets.ConfirmDialog.ActionStyle style = Singularity.Widgets.ConfirmDialog.ActionStyle.DEFAULT) {
            _secondary_btn.label = label;
            _secondary_btn.visible = true;
            style_button (_secondary_btn, style);
        }

        private void respond (Singularity.Widgets.ConfirmDialog.Response r) {
            _responded = true;
            response (r);
            if (closes_on_response && (r != Singularity.Widgets.ConfirmDialog.Response.PRIMARY || closes_on_primary)) fade_out ();
        }

        public new void present () {
            open_dialog ();
        }

        public override void open_dialog () {
            _responded = false;
            opacity = 0;
            if (_anim != null) _anim.skip ();
            base.present ();
            _anim = new Singularity.Animation.TimedAnimation (this, 0, 1, 160,
                Singularity.Animation.TimedAnimation.Easing.EASE_OUT_CUBIC);
            _anim.tick.connect (() => { opacity = _anim.value; });
            _anim.done.connect (() => { _anim = null; });
            _anim.play ();
        }

        public override void close_dialog () {
            if (!_responded) {
                _responded = true;
                response (Singularity.Widgets.ConfirmDialog.Response.CANCEL);
            }
            fade_out ();
        }

        public void fade_out () {
            if (_anim != null) _anim.skip ();
            _anim = new Singularity.Animation.TimedAnimation (this, 1, 0, 120,
                Singularity.Animation.TimedAnimation.Easing.EASE_IN_CUBIC);
            _anim.tick.connect (() => { opacity = _anim.value; });
            _anim.done.connect (() => {
                _anim = null;
                hide ();
            });
            _anim.play ();
        }
    }
}
