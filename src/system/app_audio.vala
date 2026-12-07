namespace Singularity {

    public class AppAudioPolicy : Object {
        public string key { get; construct; }
        public double volume { get; set; default = -1; }
        public double max { get; set; default = 100; }
        public string output { get; set; default = ""; }

        public AppAudioPolicy(string key) {
            Object(key: key);
        }

        public bool empty {
            get { return volume < 0 && max >= 100 && output == ""; }
        }
    }

    public class AppAudioEvent : Object {
        public string key { get; construct; }
        public string name { get; construct; }
        public string icon_name { get; construct; }
        public int64 started { get; construct; }
        public int64 seconds { get; set; default = 0; }

        public AppAudioEvent(string key, string name, string icon_name, int64 started) {
            Object(key: key, name: name, icon_name: icon_name, started: started);
        }
    }

    public class AppAudio : Object {
        public const double DUCK_LEVEL = 0.25;
        public const int HISTORY_LIMIT = 100;
        public const int64 HISTORY_MIN_SECONDS = 2;
        private const string[] VOICE_ROLES = { "phone", "communication", "voice" };

        private static AppAudio? instance = null;

        public bool ducking { get; private set; default = false; }
        private bool _duck_for_voice = true;

        public bool duck_for_voice {
            get { return _duck_for_voice; }
            set {
                if (_duck_for_voice == value) return;
                _duck_for_voice = value;
                schedule_save();
                changed();
                sync();
            }
        }

        public signal void changed();
        public signal void history_changed();

        private AudioManager audio;
        private Gee.HashMap<string, AppAudioPolicy> policies = new Gee.HashMap<string, AppAudioPolicy>();
        private Gee.ArrayList<AppAudioEvent> events = new Gee.ArrayList<AppAudioEvent>();
        private Gee.HashMap<uint32, AppAudioEvent> playing = new Gee.HashMap<uint32, AppAudioEvent>();
        private Gee.HashMap<uint32, double?> ducked = new Gee.HashMap<uint32, double?>();
        private Gee.HashSet<uint32> settled = new Gee.HashSet<uint32>();
        private bool calls_active = false;
        private FileMonitor? monitor = null;
        private int64 written_at = 0;
        private uint save_timer = 0;

        public static AppAudio get_default() {
            if (instance == null) instance = new AppAudio(AudioManager.get_default());
            return instance;
        }

        public static string path() {
            return Path.build_filename(Environment.get_user_config_dir(), "singularity", "app-audio.json");
        }

        public AppAudio(AudioManager audio) {
            this.audio = audio;
            load();
            audio.mixer_changed.connect(sync);
            audio.devices_changed.connect(sync);
            watch();
            sync();
        }

        public void follow_calls(CallMonitor calls) {
            calls_active = calls.voice_active;
            calls.changed.connect(() => {
                calls_active = calls.voice_active;
                sync();
            });
            sync();
        }

        public AppAudioPolicy policy(string key) {
            var p = policies[key];
            if (p == null) {
                p = new AppAudioPolicy(key);
                policies[key] = p;
            }
            return p;
        }

        public Gee.List<AppAudioEvent> history() {
            var list = new Gee.ArrayList<AppAudioEvent>();
            list.add_all(events);
            list.sort((a, b) => a.started == b.started ? 0 : (a.started > b.started ? -1 : 1));
            return list;
        }

        public void clear_history() {
            events.clear();
            history_changed();
            schedule_save();
        }

        public void set_volume(uint32 index, double value) {
            string key = audio.stream_key(index);
            if (key == "") {
                audio.update_app_volume(index, value);
                return;
            }
            var p = policy(key);
            value = value.clamp(0, p.max);
            p.volume = value;
            if (ducking && !is_voice(index)) {
                ducked[index] = value;
                audio.update_app_volume(index, value * DUCK_LEVEL);
            } else {
                audio.update_app_volume(index, value);
            }
            schedule_save();
            changed();
        }

        public void set_max(string key, double max) {
            var p = policy(key);
            p.max = max.clamp(5, 100);
            if (p.volume > p.max) p.volume = p.max;
            schedule_save();
            changed();
            enforce();
        }

        public void set_output(uint32 index, string sink_name) {
            string key = audio.stream_key(index);
            if (key != "") {
                policy(key).output = sink_name == default_sink() ? "" : sink_name;
                schedule_save();
                changed();
            }
            audio.move_app(index, sink_name);
        }

        public string output_of(uint32 index) {
            return audio.sink_name(audio.stream_sink(index));
        }

        public double max_of(uint32 index) {
            string key = audio.stream_key(index);
            return key == "" ? 100 : policy(key).max;
        }

        public string? export(string app_id) {
            var p = policies[app_id];
            if (p == null || p.empty) return null;
            var o = new Json.Object();
            if (p.volume >= 0) o.set_double_member("volume", p.volume);
            if (p.max < 100) o.set_double_member("max", p.max);
            var node = new Json.Node(Json.NodeType.OBJECT);
            node.set_object(o);
            return Json.to_string(node, false);
        }

        public bool import(string app_id, string text) {
            try {
                var node = Json.from_string(text);
                if (node == null || node.get_node_type() != Json.NodeType.OBJECT) return false;
                var o = node.get_object();
                var p = policy(app_id);
                if (o.has_member("volume")) p.volume = o.get_double_member("volume").clamp(0, 100);
                if (o.has_member("max")) p.max = o.get_double_member("max").clamp(5, 100);
                if (p.volume > p.max) p.volume = p.max;
                schedule_save();
                changed();
                return true;
            } catch (Error e) {
                return false;
            }
        }

        private string default_sink() {
            return audio.sink_name(audio.default_sink_index);
        }

        private bool is_voice(uint32 index) {
            string role = audio.stream_role(index);
            return role in VOICE_ROLES;
        }

        private void sync() {
            var present = new Gee.HashSet<uint32>();
            bool voice = calls_active;
            foreach (var input in audio.sink_inputs) {
                if (input == null) continue;
                present.add(input.index);
                if (is_voice(input.index)) voice = true;
            }
            foreach (var input in audio.sink_inputs) {
                if (input == null || settled.contains(input.index)) continue;
                settled.add(input.index);
                arrived(input);
            }
            var gone = new Gee.ArrayList<uint32>();
            foreach (var index in settled) {
                if (!present.contains(index)) gone.add(index);
            }
            foreach (var index in gone) {
                settled.remove(index);
                ducked.unset(index);
                left(index);
            }
            duck(voice && duck_for_voice);
            enforce();
        }

        private void arrived(AudioManager.SinkInput? input) {
            string key = audio.stream_key(input.index);
            if (key == "") return;
            var started = new AppAudioEvent(key, input.app_name, input.icon_name, get_real_time() / TimeSpan.SECOND);
            playing[input.index] = started;
            var p = policies[key];
            if (p == null) return;
            if (p.volume >= 0) audio.update_app_volume(input.index, double.min(p.volume, p.max));
            if (p.output != "" && output_known(p.output) && audio.sink_name(audio.stream_sink(input.index)) != p.output) {
                audio.move_app(input.index, p.output);
            }
        }

        private bool output_known(string name) {
            foreach (var s in audio.sinks) {
                if (s.name == name) return true;
            }
            return false;
        }

        private void left(uint32 index) {
            var e = playing[index];
            playing.unset(index);
            if (e == null) return;
            e.seconds = get_real_time() / TimeSpan.SECOND - e.started;
            if (e.seconds < HISTORY_MIN_SECONDS) return;
            events.add(e);
            while (events.size > HISTORY_LIMIT) events.remove_at(0);
            history_changed();
            schedule_save();
        }

        private void duck(bool voice) {
            if (voice == ducking && !voice) return;
            if (voice) {
                foreach (var input in audio.sink_inputs) {
                    if (input == null || is_voice(input.index) || ducked.has_key(input.index)) continue;
                    ducked[input.index] = input.volume;
                    audio.update_app_volume(input.index, input.volume * DUCK_LEVEL);
                }
            } else {
                foreach (var entry in ducked.entries) {
                    audio.update_app_volume(entry.key, entry.value);
                }
                ducked.clear();
            }
            if (ducking != voice) {
                ducking = voice;
                changed();
            }
        }

        private void enforce() {
            foreach (var input in audio.sink_inputs) {
                if (input == null || ducked.has_key(input.index)) continue;
                string key = audio.stream_key(input.index);
                var p = key != "" ? policies[key] : null;
                if (p != null && input.volume > p.max + 0.5) audio.update_app_volume(input.index, p.max);
            }
        }

        private void load() {
            policies.clear();
            events.clear();
            _duck_for_voice = true;
            try {
                string text;
                if (!FileUtils.get_contents(path(), out text)) return;
                var node = Json.from_string(text);
                if (node == null || node.get_node_type() != Json.NodeType.OBJECT) return;
                var root = node.get_object();
                _duck_for_voice = root.get_boolean_member_with_default("duck-for-voice", true);
                if (root.has_member("apps")) {
                    var apps = root.get_object_member("apps");
                    foreach (string key in apps.get_members()) {
                        var o = apps.get_object_member(key);
                        var p = policy(key);
                        p.volume = o.get_double_member_with_default("volume", -1);
                        p.max = o.get_double_member_with_default("max", 100);
                        p.output = o.get_string_member_with_default("output", "");
                    }
                }
                if (root.has_member("history")) {
                    root.get_array_member("history").foreach_element((a, i, n) => {
                        var o = n.get_object();
                        if (o == null) return;
                        var e = new AppAudioEvent(o.get_string_member_with_default("key", ""),
                            o.get_string_member_with_default("name", ""),
                            o.get_string_member_with_default("icon", ""),
                            o.get_int_member_with_default("started", 0));
                        e.seconds = o.get_int_member_with_default("seconds", 0);
                        events.add(e);
                    });
                }
            } catch (Error e) {
                debug("app audio: %s", e.message);
            }
        }

        private void watch() {
            try {
                var file = File.new_for_path(path());
                monitor = file.monitor_file(FileMonitorFlags.NONE, null);
                monitor.changed.connect((f, other, kind) => {
                    if (kind != FileMonitorEvent.CHANGES_DONE_HINT && kind != FileMonitorEvent.CREATED) return;
                    if (get_monotonic_time() - written_at < 1000000) return;
                    load();
                    changed();
                    history_changed();
                });
            } catch (Error e) {
                monitor = null;
            }
        }

        private void schedule_save() {
            if (save_timer != 0) return;
            save_timer = Timeout.add(400, () => {
                save_timer = 0;
                save();
                return Source.REMOVE;
            });
        }

        private void save() {
            var b = new Json.Builder();
            b.begin_object();
            b.set_member_name("duck-for-voice");
            b.add_boolean_value(duck_for_voice);
            b.set_member_name("apps");
            b.begin_object();
            foreach (var entry in policies.entries) {
                var p = entry.value;
                if (p.empty) continue;
                b.set_member_name(entry.key);
                b.begin_object();
                if (p.volume >= 0) {
                    b.set_member_name("volume");
                    b.add_double_value(p.volume);
                }
                if (p.max < 100) {
                    b.set_member_name("max");
                    b.add_double_value(p.max);
                }
                if (p.output != "") {
                    b.set_member_name("output");
                    b.add_string_value(p.output);
                }
                b.end_object();
            }
            b.end_object();
            b.set_member_name("history");
            b.begin_array();
            foreach (var e in events) {
                b.begin_object();
                b.set_member_name("key");
                b.add_string_value(e.key);
                b.set_member_name("name");
                b.add_string_value(e.name);
                b.set_member_name("icon");
                b.add_string_value(e.icon_name);
                b.set_member_name("started");
                b.add_int_value(e.started);
                b.set_member_name("seconds");
                b.add_int_value(e.seconds);
                b.end_object();
            }
            b.end_array();
            b.end_object();
            try {
                DirUtils.create_with_parents(Path.get_dirname(path()), 0700);
                written_at = get_monotonic_time();
                FileUtils.set_contents(path(), Json.to_string(b.get_root(), true));
            } catch (Error e) {
                warning("app audio: %s", e.message);
            }
        }
    }
}
