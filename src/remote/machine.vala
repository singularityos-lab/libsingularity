namespace Singularity.Remote {

    public errordomain MachineError {
        NOT_INSTALLED,
        INVALID,
        FAILED
    }

    /**
     * A guest machine an app provides, run by sinty-virtualization when a
     * program asks for it.
     *
     * The app describes the machine in `singularity/machines/NAME.machine`
     * of a data directory, a key file whose `[Machine]` group names the
     * `Kernel`, `Initrd` and `Disk` relative to the file, the `Memory` in
     * MiB, the `Processors`, the guest `CommandLine`, the screen `Width`
     * and `Height`, the `PixelOrder` and whether it wants the Sinty
     * `Input` device. The machine keeps its data disk, created on first
     * start, in `sinty-virtualization/NAME` of the user's data directory,
     * and serves its heads on a socket of the user's runtime directory.
     */
    public class GuestMachine : Object {
        public string name { get; construct; }
        public string description_path { get; construct; }
        public string heads_path { get; private set; }
        public string state_path { get; private set; }
        public string log_path { get; private set; }
        public bool running { get; private set; }

        /**
         * Emitted when the machine process ends, with its exit status, or
         * the negated signal that ended it.
         */
        public signal void stopped (int status);

        private Subprocess? process;
        private string program = "sinty-virtualization";

        private const int READY_SECONDS = 30;
        private const int64 LOG_LIMIT = 2 * 1024 * 1024;

        public GuestMachine (string name, string description_path) {
            Object (name: name, description_path: description_path);
        }

        construct {
            heads_path = Path.build_filename (Environment.get_user_runtime_dir (),
                "sinty-virtualization-%s.sock".printf (name));
            state_path = Path.build_filename (Environment.get_user_data_dir (), "sinty-virtualization", name);
            log_path = Path.build_filename (state_path, "serial.log");
        }

        /** Finds the machine an installed app describes as `name`, or null. */
        public static GuestMachine? find (string name) {
            if (!valid_name (name)) return null;
            var file = name + ".machine";
            string[] dirs = { Environment.get_user_data_dir () };
            foreach (unowned string dir in Environment.get_system_data_dirs ()) dirs += dir;
            foreach (var dir in dirs) {
                var path = Path.build_filename (dir, "singularity", "machines", file);
                if (FileUtils.test (path, FileTest.IS_REGULAR)) return new GuestMachine (name, path);
            }
            return null;
        }

        public static bool valid_name (string name) {
            if (name.length == 0 || name.length > 64) return false;
            for (int i = 0; i < name.length; i++) {
                char c = name[i];
                if (!(c.isalnum () || c == '-' || c == '_')) return false;
            }
            return true;
        }

        /** Uses `path` in place of sinty-virtualization from the search path. */
        public void set_program (string path) {
            program = path;
        }

        /**
         * The arguments sinty-virtualization runs the machine with, its
         * files resolved against the real place of the description.
         */
        public string[] arguments () throws Error {
            var keys = new KeyFile ();
            keys.load_from_file (description_path, KeyFileFlags.NONE);
            const string GROUP = "Machine";
            var real = Posix.realpath (description_path);
            if (real == null) throw new MachineError.INVALID ("%s cannot be resolved", description_path);
            var base_dir = Path.get_dirname (real);
            string[] args = {};
            args += program;
            args += "--kernel";
            args += resolve (base_dir, keys.get_string (GROUP, "Kernel"));
            if (keys.has_key (GROUP, "Initrd")) {
                args += "--initrd";
                args += resolve (base_dir, keys.get_string (GROUP, "Initrd"));
            }
            if (keys.has_key (GROUP, "Disk")) {
                args += "--disk";
                args += resolve (base_dir, keys.get_string (GROUP, "Disk"));
            }
            args += "--data";
            args += Path.build_filename (state_path, "data.disk");
            args += "--memory";
            args += positive (keys, GROUP, "Memory", 2048).to_string ();
            if (keys.has_key (GROUP, "Processors")) {
                args += "--processors";
                args += positive (keys, GROUP, "Processors", 1).to_string ();
            }
            args += "--size";
            args += "%dx%d".printf (positive (keys, GROUP, "Width", 1280), positive (keys, GROUP, "Height", 800));
            if (keys.has_key (GROUP, "PixelOrder")) {
                args += "--pixel-order";
                args += keys.get_string (GROUP, "PixelOrder");
            }
            if (keys.has_key (GROUP, "Input") && keys.get_boolean (GROUP, "Input")) args += "--sinty-input";
            args += "--control";
            args += Path.build_filename (state_path, "control");
            args += "--heads";
            args += heads_path;
            if (keys.has_key (GROUP, "CommandLine")) {
                args += "--append";
                args += keys.get_string (GROUP, "CommandLine");
            }
            return args;
        }

        private static string resolve (string base_dir, string relative) throws Error {
            if (relative == "" || Path.is_absolute (relative) || ".." in relative.split ("/")) {
                throw new MachineError.INVALID ("%s is not a file beside the description", relative);
            }
            return Path.build_filename (base_dir, relative);
        }

        private static int positive (KeyFile keys, string group, string key, int fallback) throws Error {
            if (!keys.has_key (group, key)) return fallback;
            var value = keys.get_integer (group, key);
            if (value <= 0) throw new MachineError.INVALID ("%s must be positive", key);
            return value;
        }

        /**
         * Starts the machine and returns once it serves its heads, or
         * throws if it stopped or did not answer in time.
         */
        public async void start (Cancellable? cancellable = null) throws Error {
            if (running) return;
            var args = arguments ();
            DirUtils.create_with_parents (Path.build_filename (state_path, "control"), 0700);
            FileUtils.remove (heads_path);
            set_aside (log_path, log_path + ".old");
            FileUtils.remove (log_path + ".1");
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
            process = launcher.spawnv (args);
            var output = process.get_stdout_pipe ();
            var path = log_path;
            new Thread<void> ("machine-log", () => record (output, path));
            running = true;
            process.wait_async.begin (null, (obj, res) => {
                int status = 0;
                try {
                    process.wait_async.end (res);
                    status = process.get_if_exited () ? process.get_exit_status () : -process.get_term_sig ();
                } catch (Error e) {
                    status = -1;
                }
                running = false;
                process = null;
                stopped (status);
            });
            int waited = 0;
            while (!FileUtils.test (heads_path, FileTest.EXISTS)) {
                if (cancellable != null && cancellable.is_cancelled ()) {
                    stop ();
                    throw new IOError.CANCELLED ("cancelled");
                }
                if (!running) throw new MachineError.FAILED ("the %s machine stopped while starting", name);
                if (waited >= READY_SECONDS * 10) {
                    stop ();
                    throw new MachineError.FAILED ("the %s machine did not start", name);
                }
                Timeout.add (100, start.callback);
                yield;
                waited++;
            }
        }

        private static void set_aside (string path, string aside) {
            Posix.Stat info;
            if (Posix.stat (path, out info) != 0) return;
            if (info.st_size > LOG_LIMIT) {
                FileUtils.remove (path);
                return;
            }
            FileUtils.rename (path, aside);
        }

        private static void record (InputStream output, string path) {
            var buffer = new uint8[65536];
            var log = FileStream.open (path, "w");
            int64 written = 0;
            while (true) {
                ssize_t got;
                try {
                    got = output.read (buffer);
                } catch (Error e) {
                    break;
                }
                if (got <= 0) break;
                if (log == null) continue;
                log.write (buffer[0:got]);
                log.flush ();
                written += got;
                if (written < LOG_LIMIT) continue;
                log = null;
                FileUtils.rename (path, path + ".1");
                log = FileStream.open (path, "w");
                written = 0;
            }
        }

        /** Stops the machine, as if its power were cut. */
        public void stop () {
            if (process != null) process.force_exit ();
        }

        /**
         * Asks the guest through `link` to turn itself off, and stops the
         * machine if it is still running after `grace` seconds.
         */
        public void shut_down (GuestLink link, uint grace) {
            if (!running) return;
            var asked = process;
            link.power_off ();
            Timeout.add_seconds (grace, () => {
                if (process == asked) stop ();
                return Source.REMOVE;
            });
        }
    }
}
