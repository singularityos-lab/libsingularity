using Gtk;

namespace Singularity.Widgets {

    /**
     * A SelectionRow that lists the installed monospace font families.
     *
     * The selected value is a font family name, for terminals, editors and
     * other apps that let the user pick a fixed-width font.
     */
    public class MonospaceFontRow : SelectionRow {

        /**
         * Creates a row listing the installed monospace font families.
         *
         * @param title   Row label.
         * @param current Currently selected family. It is always listed,
         *                also when that font is no longer installed.
         */
        public MonospaceFontRow(string title, string current = "") {
            base(title, families(current), current);
        }

        private static string[] families(string current) {
            var names = new Gee.TreeSet<string>((a, b) => a.collate(b));
            (unowned Pango.FontFamily)[] installed;
            Pango.CairoFontMap.get_default().list_families(out installed);
            foreach (unowned var family in installed) {
                if (family.is_monospace()) names.add(family.get_name());
            }
            if (current != "") names.add(current);
            return names.to_array();
        }
    }
}
