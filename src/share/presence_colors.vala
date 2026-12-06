namespace Singularity {

    public class PresenceColors {
        public const string[] PALETTE = {
            "#e01b24", "#2ec27e", "#9141ac", "#ff7800", "#1c71d8", "#c64600", "#26a269", "#813d9c"
        };

        public static string random () {
            return PALETTE[Random.int_range (0, PALETTE.length)];
        }

        public static string for_id (string id) {
            return PALETTE[id.hash () % PALETTE.length];
        }

        public static Gdk.RGBA rgba_for_id (string id) {
            var color = Gdk.RGBA ();
            color.parse (for_id (id));
            return color;
        }
    }
}
