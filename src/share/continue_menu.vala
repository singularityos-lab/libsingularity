namespace Singularity {

    public class ContinueMenu : Object {

        public static bool append(Widgets.ContextMenu menu, string[] app_ids) {
            var ids = unique(app_ids);
            if (ids.length == 0) return false;
            var client = NearbyClient.get_default();
            client.start();
            var targets = client.app_targets();
            if (targets.size == 0) return false;
            var sub = menu.add_submenu(_("Send To"), "send-to-symbolic");
            foreach (var device in targets) {
                string device_id = device.id;
                sub.add_item(device.name, device.icon_name, () => {
                    client.move_apps.begin(device_id, ids);
                });
            }
            return true;
        }

        private static string[] unique(string[] app_ids) {
            string[] result = {};
            foreach (var id in app_ids) {
                if (id == "" || id in result) continue;
                result += id;
            }
            return result;
        }
    }
}
