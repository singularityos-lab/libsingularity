using Singularity.Remote;

void main (string[] args) {
    string home;
    try {
        home = DirUtils.make_tmp ("remote-test-XXXXXX");
    } catch (FileError e) {
        error ("%s", e.message);
    }
    Environment.set_variable ("XDG_DATA_HOME", home, true);
    Environment.set_variable ("XDG_RUNTIME_DIR", home, true);
    Test.init (ref args);

    Test.add_func ("/remote/clipboard-roundtrip", () => {
        try {
            var packed = VncSession.pack_clipboard_text ("héllo\nwörld ✓");
            string? back = VncSession.unpack_clipboard_text (packed);
            assert (back == "héllo\nwörld ✓");
        } catch (Error e) {
            assert_not_reached ();
        }
    });

    Test.add_func ("/remote/clipboard-crlf", () => {
        try {
            var raw = new ByteArray ();
            uint8[] text = "a\r\nb\0".data;
            raw.append ({ 0, 0, 0, (uint8) (text.length + 1) });
            raw.append (text);
            raw.append ({ 0 });
            var sink = new MemoryOutputStream.resizable ();
            var conv = new ConverterOutputStream (sink, new ZlibCompressor (ZlibCompressorFormat.ZLIB, -1));
            size_t written;
            conv.write_all (raw.data, out written);
            conv.close ();
            uint8[] packed = sink.steal_data ();
            packed.length = (int) sink.get_data_size ();
            assert (VncSession.unpack_clipboard_text (packed) == "a\nb");
        } catch (Error e) {
            assert_not_reached ();
        }
    });

    Test.add_func ("/remote/clipboard-damaged", () => {
        try {
            VncSession.unpack_clipboard_text ({ 1, 2, 3, 4 });
            assert_not_reached ();
        } catch (Error e) {
        }
    });

    Test.add_func ("/remote/needs-shift", () => {
        assert (RemoteDisplay.needs_shift ('A'));
        assert (RemoteDisplay.needs_shift ('_'));
        assert (RemoteDisplay.needs_shift ('|'));
        assert (RemoteDisplay.needs_shift ('>'));
        assert (!RemoteDisplay.needs_shift ('a'));
        assert (!RemoteDisplay.needs_shift ('-'));
        assert (!RemoteDisplay.needs_shift (Gdk.Key.Return));
    });

    Test.add_func ("/remote/des-vector", () => {
        var des = new Des ({ 0x13, 0x34, 0x57, 0x79, 0x9b, 0xbc, 0xdf, 0xf1 });
        var out_block = des.encrypt_block ({ 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef });
        uint8[] expected = { 0x85, 0xe8, 0x13, 0x54, 0x0f, 0x0a, 0xb4, 0x05 };
        for (int i = 0; i < 8; i++) assert (out_block[i] == expected[i]);
    });

    Test.add_func ("/remote/hostile-server", () => {
        var listener = new SocketListener ();
        uint16 port = 0;
        try {
            port = listener.add_any_inet_port (null);
        } catch (Error e) {
            assert_not_reached ();
        }
        var server = new Thread<bool> ("hostile-vnc", () => {
            try {
                var conn = listener.accept (null, null);
                var o = conn.output_stream;
                var i = conn.input_stream;
                var buf = new uint8[64];
                size_t n;
                o.write_all ("RFB 003.008\n".data, out n);
                i.read_all (buf[0:12], out n);
                o.write_all ({ 1, 1 }, out n);
                i.read_all (buf[0:1], out n);
                o.write_all ({ 0, 0, 0, 0 }, out n);
                i.read_all (buf[0:1], out n);
                var init = new ByteArray ();
                init.append ({ 0xff, 0xff, 0, 64 });
                init.append (new uint8[16]);
                init.append ({ 0, 0, 0, 0 });
                o.write_all (init.data, out n);
                var update = new ByteArray ();
                update.append ({ 0, 0, 0, 2 });
                update.append ({ 0xea, 0x60, 0, 0, 0, 100, 0, 2, 0, 0, 0, 0 });
                update.append (new uint8[100 * 2 * 4]);
                update.append ({ 0, 0, 0, 0, 0, 2, 0, 2, 0, 0, 0, 0 });
                update.append (new uint8[2 * 2 * 4]);
                update.append ({ 3, 0, 0, 0, 0x80, 0, 0, 0 });
                o.write_all (update.data, out n);
                o.flush ();
                Thread.usleep (500000);
                conn.close ();
            } catch (Error e) {
            }
            return true;
        });
        var loop = new MainLoop ();
        var session = new VncSession ("127.0.0.1", port);
        Error? closed_with = null;
        bool closed = false;
        session.closed.connect ((e) => {
            closed = true;
            closed_with = e;
            loop.quit ();
        });
        Timeout.add_seconds (10, () => {
            loop.quit ();
            return Source.REMOVE;
        });
        session.start ();
        loop.run ();
        server.join ();
        assert (closed);
        assert (closed_with != null);
        assert (session.width == Framebuffer.MAX_SIDE);
        assert (session.height == 64);
    });

    Test.add_func ("/remote/edge-color", () => {
        uint width = 64;
        uint stride = width * 4;
        uint offset = 16;
        var pixels = new uint8[offset + stride * 4];
        for (uint row = 0; row < 4; row++) {
            for (uint x = 0; x < width; x++) {
                uint at = offset + row * stride + x * 4;
                pixels[at] = 0x20;
                pixels[at + 1] = 0x40;
                pixels[at + 2] = 0xc0;
                pixels[at + 3] = 0xff;
            }
        }
        pixels[offset + 2 * stride + 3 * 4] = 0xff;
        int fd = edge_file (pixels);
        var abgr = Singularity.Remote.EdgeColor.sample (fd, 0x34324241, width, 4, stride, offset, 2);
        assert (abgr != null);
        assert ((int) Math.round (abgr.red * 255) == 0x20);
        assert ((int) Math.round (abgr.green * 255) == 0x40);
        assert ((int) Math.round (abgr.blue * 255) == 0xc0);
        var argb = Singularity.Remote.EdgeColor.sample (fd, 0x34325258, width, 4, stride, offset, 2);
        assert (argb != null);
        assert ((int) Math.round (argb.red * 255) == 0xc0);
        assert ((int) Math.round (argb.blue * 255) == 0x20);
        assert (Singularity.Remote.EdgeColor.sample (fd, 0x36314752, width, 4, stride, offset, 2) == null);
        for (uint x = 0; x < width / 2; x++) pixels[offset + 2 * stride + x * 4] = 0xf0;
        Posix.close (fd);
        fd = edge_file (pixels);
        assert (Singularity.Remote.EdgeColor.sample (fd, 0x34324241, width, 4, stride, offset, 2) == null);
        for (uint x = 0; x < width; x++) pixels[offset + 2 * stride + x * 4 + 3] = 0x80;
        Posix.close (fd);
        fd = edge_file (pixels);
        assert (Singularity.Remote.EdgeColor.sample (fd, 0x34324241, width, 4, stride, offset, 2) == null);
        Posix.close (fd);
    });

    Test.add_func ("/remote/machine-arguments", () => {
        var app = machine_app ();
        var machine = Singularity.Remote.GuestMachine.find ("android");
        assert (machine != null);
        assert (Singularity.Remote.GuestMachine.find ("../android") == null);
        assert (Singularity.Remote.GuestMachine.find ("missing") == null);
        string[] arguments = {};
        try {
            arguments = machine.arguments ();
        } catch (Error e) {
            error ("%s", e.message);
        }
        var joined = string.joinv ("|", arguments);
        assert (arguments[0] == "sinty-virtualization");
        assert (("|--kernel|" + app + "/kernel|") in joined);
        assert (("|--disk|" + app + "/system.disk|") in joined);
        assert (("|--data|" + machine.state_path + "/data.disk|") in joined);
        assert ("|--memory|4096|--processors|4|--size|1280x800|--pixel-order|xbgr|--sinty-input|" in joined);
        assert (("|--heads|" + machine.heads_path + "|") in joined);
        assert (joined.has_suffix ("|--append|console=ttyS0 quiet"));
        try {
            FileUtils.set_contents (Path.build_filename (app, "android.machine"),
                "[Machine]\nKernel=../kernel\n");
            machine.arguments ();
            assert_not_reached ();
        } catch (Error e) {
            assert (e is Singularity.Remote.MachineError.INVALID);
        }
    });

    Test.add_func ("/remote/machine-start", () => {
        machine_app ();
        var machine = Singularity.Remote.GuestMachine.find ("android");
        var fake = Path.build_filename (Environment.get_user_data_dir (), "fake-vmm");
        try {
            FileUtils.set_contents (fake, "#!/bin/sh\necho booting\nwhile [ \"$1\" != --heads ]; do shift; done\n: > \"$2\"\nexec sleep 30\n");
            DirUtils.create_with_parents (machine.state_path, 0700);
            FileUtils.set_contents (machine.log_path, "an earlier run that went on and on\n");
            FileUtils.set_contents (machine.log_path + ".1", "older still\n");
        } catch (Error e) {
            error ("%s", e.message);
        }
        FileUtils.chmod (fake, 0755);
        machine.set_program (fake);
        var loop = new MainLoop ();
        Error? failure = null;
        machine.start.begin (null, (obj, res) => {
            try {
                machine.start.end (res);
            } catch (Error e) {
                failure = e;
            }
            loop.quit ();
        });
        loop.run ();
        assert (failure == null);
        assert (machine.running);
        assert (FileUtils.test (machine.heads_path, FileTest.EXISTS));
        string logged = "";
        for (int i = 0; i < 50 && logged == ""; i++) {
            Thread.usleep (100000);
            try {
                FileUtils.get_contents (machine.log_path, out logged);
            } catch (Error e) {
            }
        }
        assert (logged == "booting\n");
        string earlier;
        try {
            FileUtils.get_contents (machine.log_path + ".old", out earlier);
        } catch (Error e) {
            error ("%s", e.message);
        }
        assert (earlier == "an earlier run that went on and on\n");
        assert (!FileUtils.test (machine.log_path + ".1", FileTest.EXISTS));
        int status = 0;
        machine.stopped.connect ((s) => { status = s; loop.quit (); });
        machine.stop ();
        loop.run ();
        assert (!machine.running);
        assert (status == -(int) Posix.Signal.KILL);
        FileUtils.remove (machine.heads_path);
    });

    Test.add_func ("/remote/machine-shut-down", () => {
        assert (shut_down_status (true) == 0);
        assert (shut_down_status (false) == -(int) Posix.Signal.KILL);
    });

    Test.run ();
}

string machine_app () {
    var app = Path.build_filename (Environment.get_user_data_dir (), "app");
    var machines = Path.build_filename (Environment.get_user_data_dir (), "singularity", "machines");
    DirUtils.create_with_parents (app, 0700);
    DirUtils.create_with_parents (machines, 0700);
    try {
        FileUtils.set_contents (Path.build_filename (app, "android.machine"),
            "[Machine]\nKernel=kernel\nInitrd=initrd.img\nDisk=system.disk\nMemory=4096\nProcessors=4\n" +
            "Width=1280\nHeight=800\nPixelOrder=xbgr\nInput=true\nCommandLine=console=ttyS0 quiet\n");
    } catch (Error e) {
        error ("%s", e.message);
    }
    var link = Path.build_filename (machines, "android.machine");
    FileUtils.remove (link);
    FileUtils.symlink (Path.build_filename (app, "android.machine"), link);
    return Posix.realpath (app);
}

int edge_file (uint8[] pixels) {
    string path = Path.build_filename (Environment.get_tmp_dir (), "edge-color-%d".printf (Posix.getpid ()));
    try {
        FileUtils.set_data (path, pixels);
    } catch (FileError e) {
        error ("%s", e.message);
    }
    int fd = Posix.open (path, Posix.O_RDONLY);
    FileUtils.unlink (path);
    return fd;
}

int shut_down_status (bool obeys) {
    machine_app ();
    var machine = Singularity.Remote.GuestMachine.find ("android");
    var dir = Environment.get_user_data_dir ();
    var off = Path.build_filename (dir, "off");
    var fake = Path.build_filename (dir, "fake-vmm");
    FileUtils.remove (off);
    try {
        FileUtils.set_contents (fake, "#!/bin/sh\nwhile [ \"$1\" != --heads ]; do shift; done\n: > \"$2\"\n" +
            "while [ ! -e '%s' ]; do sleep 0.1; done\n".printf (off));
    } catch (Error e) {
        error ("%s", e.message);
    }
    FileUtils.chmod (fake, 0755);
    machine.set_program (fake);
    var loop = new MainLoop ();
    machine.start.begin (null, (obj, res) => {
        try {
            machine.start.end (res);
        } catch (Error e) {
            error ("%s", e.message);
        }
        loop.quit ();
    });
    loop.run ();
    var socket_path = Path.build_filename (dir, "guest.sock");
    FileUtils.remove (socket_path);
    var guest = new SocketListener ();
    try {
        guest.add_address (new UnixSocketAddress (socket_path), SocketType.STREAM, SocketProtocol.DEFAULT, null, null);
    } catch (Error e) {
        error ("%s", e.message);
    }
    guest.accept_async.begin (null, (obj, res) => {
        try {
            var connection = guest.accept_async.end (res);
            var record = new uint8[Singularity.Remote.GuestMessage.SIZE];
            var input = connection.input_stream;
            while (true) {
                size_t read;
                input.read_all (record, out read);
                if (read < record.length) return;
                if (record[0] != Singularity.Remote.GuestMessage.POWER_OFF) continue;
                if (obeys) FileUtils.set_contents (off, "");
                return;
            }
        } catch (Error e) {
            error ("%s", e.message);
        }
    });
    var link = new Singularity.Remote.GuestLink (socket_path);
    try {
        link.start ();
    } catch (Error e) {
        error ("%s", e.message);
    }
    int status = 1;
    machine.stopped.connect ((s) => { status = s; loop.quit (); });
    machine.shut_down (link, 1);
    loop.run ();
    link.stop ();
    guest.close ();
    FileUtils.remove (machine.heads_path);
    FileUtils.remove (off);
    return status;
}
