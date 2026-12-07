namespace Singularity.Collab {

    /**
     * Sinty AI as a collaborator of this application. It joins when the system
     * agent runs an intent here and leaves after a while without one, so every
     * window, Collab session and live session shows it beside the people.
     */
    public class AgentPresence : Object {
        public const string ID = "sinty-ai";
        public const string COLOR = "#8a5cf5";
        private const uint IDLE_SECONDS = 8;

        private static AgentPresence? instance = null;

        public string name { get { return _("Sinty AI"); } }
        public bool active { get; private set; default = false; }
        public string intent { get; private set; default = ""; }

        public signal void joined();
        public signal void left();
        public signal void acting(string intent, Json.Object args);

        private uint idle_id = 0;
        private int sessions = 0;

        public static AgentPresence get_default() {
            if (instance == null) instance = new AgentPresence();
            return instance;
        }

        /** The name other people see for the agent of //owner//. */
        public string owned_name(string owner) {
            if (owner == "") return name;
            return _("%s's Sinty AI").printf(owner);
        }

        internal void claim() {
            sessions++;
        }

        internal void release() {
            if (sessions > 0) sessions--;
        }

        internal void touch(string intent_name, Json.Object args) {
            intent = intent_name;
            if (idle_id != 0) Source.remove(idle_id);
            idle_id = Timeout.add_seconds(IDLE_SECONDS, () => {
                idle_id = 0;
                active = false;
                intent = "";
                left();
                return Source.REMOVE;
            });
            if (!active) {
                active = true;
                joined();
                if (sessions == 0) announce();
            }
            acting(intent_name, args);
        }

        private void announce() {
            var app = GLib.Application.get_default() as Gtk.Application;
            if (app == null) return;
            var window = app.get_active_window() as Singularity.Widgets.Window;
            if (window == null) return;
            window.add_toast(new Singularity.Widgets.Toast(_("%s joined").printf(name)));
        }
    }
}
