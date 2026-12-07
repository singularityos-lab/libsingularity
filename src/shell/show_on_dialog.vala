using Sit;

namespace Singularity.Shell {

    public class ShowOnDialog : ShellConfirmDialog {
        private Singularity.Widgets.PreferencesGroup list;
        private Label status;
        private Spinner spinner;
        private Box waiting;
        private ulong changed_id = 0;
        private ulong searching_id = 0;
        private ulong failed_id = 0;

        public ShowOnDialog(Sit.Application? app) {
            base(app, _("Show on Another Screen"), "video-display-symbolic",
                _("Your screen appears on the one you pick, as it is here."), _("Done"));
            has_cancel = false;

            list = new Singularity.Widgets.PreferencesGroup();
            list.width_request = 360;
            custom_area.append(list);

            waiting = new Box(Orientation.HORIZONTAL, 8);
            waiting.halign = Align.CENTER;
            spinner = new Spinner();
            waiting.append(spinner);
            status = new Label("");
            status.add_css_class("dim-label");
            status.wrap = true;
            status.max_width_chars = 40;
            status.justify = Justification.CENTER;
            waiting.append(status);
            custom_area.append(waiting);

            var screens = ScreenTargets.get_default();
            changed_id = screens.changed.connect(() => rebuild());
            searching_id = screens.notify["searching"].connect(() => rebuild());
            failed_id = screens.failed.connect((reason) => {
                status.label = _("Could not show the screen: %s").printf(reason);
                waiting.visible = true;
            });
            response.connect(() => {
                disconnect_all();
                Timeout.add(200, () => {
                    destroy();
                    return Source.REMOVE;
                });
            });
            rebuild();
            screens.search.begin();
        }

        private void disconnect_all() {
            var screens = ScreenTargets.get_default();
            if (changed_id != 0) screens.disconnect(changed_id);
            if (searching_id != 0) screens.disconnect(searching_id);
            if (failed_id != 0) screens.disconnect(failed_id);
            changed_id = searching_id = failed_id = 0;
        }

        private void rebuild() {
            var screens = ScreenTargets.get_default();
            list.clear();
            var targets = screens.targets();
            foreach (var target in targets) list.add_row(row_for(target));
            list.visible = targets.size > 0;
            spinner.spinning = screens.searching;
            spinner.visible = screens.searching;
            if (screens.searching) {
                status.label = _("Looking for screens nearby…");
            } else if (targets.size == 0) {
                status.label = _("No screens found. TVs and receivers need to be on the same network, or in Wi-Fi Direct range.");
            } else {
                status.label = "";
            }
            waiting.visible = status.label != "";
        }

        private Widget row_for(ScreenTarget target) {
            var screens = ScreenTargets.get_default();
            bool shown = screens.is_showing(target);
            var row = new Singularity.Widgets.ActionRow(target.name,
                shown ? _("Showing your screen") : target.description(), target.icon_name);
            var button = new Button.with_label(shown ? _("Stop") : _("Show"));
            button.valign = Align.CENTER;
            var chosen = target;
            button.clicked.connect(() => {
                if (screens.is_showing(chosen)) {
                    screens.stop.begin();
                    return;
                }
                status.label = _("Connecting to %s…").printf(chosen.name);
                waiting.visible = true;
                screens.show.begin(chosen);
            });
            row.add_suffix(button);
            return row;
        }
    }
}
