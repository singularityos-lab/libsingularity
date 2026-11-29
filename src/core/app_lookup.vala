namespace Singularity {

    public class AppLookup : Object {
        public static AppInfo? find(string app_id) {
            string wanted = app_id + ".desktop";
            foreach (var info in AppInfo.get_all()) {
                if (info.get_id() == wanted) return info;
            }
            return null;
        }
    }
}
