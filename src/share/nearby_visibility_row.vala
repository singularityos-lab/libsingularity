using Sit;

namespace Singularity.Widgets {

    public class NearbyVisibilityRow : SelectionRow {
        private NearbyClient client;
        private ulong changed_id = 0;
        private uint ticker = 0;

        public signal void mode_chosen(string mode);

        public NearbyVisibilityRow() {
            string[] labels = {};
            string[] details = {};
            foreach (string mode in NearbyClient.VISIBILITIES) {
                labels += NearbyClient.visibility_label(mode);
                details += NearbyClient.visibility_detail(mode);
            }
            var c = NearbyClient.get_default();
            base.with_details(_("Who Can See This Device"), labels, details, null, NearbyClient.visibility_label(c.visibility));
            client = c;
            icon_name = "network-wireless-symbolic";
            selected.connect((label) => {
                foreach (string mode in NearbyClient.VISIBILITIES) {
                    if (NearbyClient.visibility_label(mode) != label) continue;
                    client.choose_visibility.begin(mode);
                    mode_chosen(mode);
                    return;
                }
            });
            changed_id = client.changed.connect(sync);
            map.connect(() => {
                sync();
                if (ticker == 0) ticker = Timeout.add_seconds(15, () => {
                    sync();
                    return Source.CONTINUE;
                });
            });
            unmap.connect(() => {
                if (ticker != 0) Source.remove(ticker);
                ticker = 0;
            });
            destroy.connect(() => {
                if (changed_id != 0) client.disconnect(changed_id);
                changed_id = 0;
            });
            sync();
        }

        private void sync() {
            current_value = NearbyClient.visibility_label(client.visibility);
            subtitle = client.visibility == "everyone" ? client.visibility_status() : NearbyClient.visibility_detail(client.visibility);
        }
    }
}
