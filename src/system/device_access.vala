using GLib;

namespace Singularity.Privacy {

    /**
     * The answer the user gave on whether an app may use a device such as
     * the microphone or the camera, kept in the permission store, where the
     * Privacy page of Settings shows it and the user can change it.
     *
     * An app asks the user only when `kept` has no answer, then calls
     * `remember`. Without a permission store nothing is kept and the app
     * asks every time.
     */
    public class DeviceAccess : Object {
        public string app_id { get; construct; }
        public string device { get; construct; }

        /** Emitted when the answer kept for the app changes. */
        public signal void changed (bool allowed);

        private PermissionStore store = PermissionStore.get_default ();

        /**
         * @param app_id  The app the answer is kept for
         * @param device  "microphone" or "camera", as the portals name them
         */
        public DeviceAccess (string app_id, string device) {
            Object (app_id: app_id, device: device);
            store.changed.connect ((table, id) => {
                if (table == PermissionStore.TABLE_DEVICES && id == device) refresh.begin ();
            });
        }

        /** Returns the answer kept for the app, or null when there is none. */
        public async bool? kept () {
            if (!yield store.probe ()) return null;
            foreach (var entry in yield store.lookup (PermissionStore.TABLE_DEVICES, device)) {
                if (entry.app_id != app_id) continue;
                if (entry.first == "yes") return true;
                if (entry.first == "no") return false;
            }
            return null;
        }

        /** Keeps the user's answer for the app. */
        public async void remember (bool allowed) {
            if (!store.available) return;
            yield store.set_permission (PermissionStore.TABLE_DEVICES, device, app_id,
                                        { allowed ? "yes" : "no" });
        }

        private async void refresh () {
            var answer = yield kept ();
            changed (answer == true);
        }
    }
}
