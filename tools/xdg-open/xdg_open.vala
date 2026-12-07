int open_in_session (string[] args) {
    string[] argv = { "/usr/bin/ush", "--open-uri" };
    foreach (unowned string target in args[1:args.length]) {
        argv += target;
    }
    Posix.execv (argv[0], argv);
    stderr.printf ("xdg-open: cannot run %s: %s\n", argv[0], Posix.strerror (Posix.errno));
    return 4;
}

int open_target (string target) {
    var file = File.new_for_commandline_arg (target);
    if (file.has_uri_scheme ("file") && !file.query_exists ()) {
        stderr.printf ("xdg-open: file '%s' does not exist\n", target);
        return 2;
    }
    try {
        AppInfo.launch_default_for_uri (file.get_uri (), null);
    } catch (Error e) {
        stderr.printf ("xdg-open: no method available for opening '%s': %s\n", target, e.message);
        return 3;
    }
    return 0;
}

int main (string[] args) {
    if (args.length < 2) {
        stderr.printf ("usage: xdg-open { file | URL }...\n");
        return 1;
    }
    if (Environment.get_variable ("USH_SESSION_ID") != null && FileUtils.test ("/usr/bin/ush", FileTest.IS_EXECUTABLE)) {
        return open_in_session (args);
    }
    int status = 0;
    foreach (unowned string target in args[1:args.length]) {
        int result = open_target (target);
        if (result != 0) {
            status = result;
        }
    }
    return status;
}
