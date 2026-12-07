using Singularity.Collab;

void exchange_text(Text[] r, string?[] pending) {
    for (int i = 0; i < r.length; i++) {
        if (pending[i] == null) continue;
        for (int j = 0; j < r.length; j++) if (j != i) r[j].merge("peer", pending[i]);
    }
}

void test_text_converges() {
    var rand = new Rand.with_seed(7);
    for (int round_set = 0; round_set < 40; round_set++) {
        Text[] r = { new Text("hello world"), new Text("hello world"), new Text("hello world") };
        for (int round = 0; round < 12; round++) {
            string?[] pending = new string?[3];
            for (int i = 0; i < 3; i++) {
                int edits = rand.int_range(1, 4);
                for (int e = 0; e < edits; e++) {
                    int len = r[i].length;
                    if (len > 0 && rand.boolean()) {
                        int off = rand.int_range(0, len);
                        r[i].delete(off, rand.int_range(1, int.min(4, len - off) + 1));
                    } else {
                        r[i].insert(rand.int_range(0, len + 1), "%c".printf((char) ('a' + rand.int_range(0, 26))) + "xy".substring(0, rand.int_range(0, 3)));
                    }
                }
                pending[i] = r[i].take_outgoing();
            }
            exchange_text(r, pending);
            assert(r[0].to_string() == r[1].to_string());
            assert(r[1].to_string() == r[2].to_string());
        }
    }
}

void test_text_events_match_content() {
    var a = new Text("abc");
    var b = new Text("abc");
    var mirror = new StringBuilder("abc");
    b.inserted.connect((off, text, author) => {
        long byte_off = mirror.str.index_of_nth_char(off);
        mirror.insert((ssize_t) byte_off, text);
    });
    b.removed.connect((off, len, author) => {
        long start = mirror.str.index_of_nth_char(off);
        long end = mirror.str.index_of_nth_char(off + len);
        mirror.erase((ssize_t) start, (ssize_t) (end - start));
    });
    a.insert(1, "ZZ");
    a.delete(4, 1);
    a.insert(0, "è");
    b.merge("a", a.take_outgoing());
    assert(b.to_string() == a.to_string());
    assert(mirror.str == b.to_string());
}

void test_text_snapshot() {
    var a = new Text("abc");
    a.insert(3, "def");
    a.delete(0, 1);
    var b = new Text();
    b.load(a.snapshot());
    assert(b.to_string() == "bcdef");
    b.insert(5, "!");
    a.merge("b", b.take_outgoing());
    assert(a.to_string() == "bcdef!");
}

void test_document_lww() {
    var a = new Document();
    var b = new Document();
    a.set("A1", "1");
    b.set("A1", "2");
    b.set("B1", "x");
    string oa = a.take_outgoing();
    string ob = b.take_outgoing();
    a.merge("b", ob);
    b.merge("a", oa);
    assert(a.get("A1") == b.get("A1"));
    assert(a.get("B1") == "x");
    a.remove("B1");
    b.merge("a", a.take_outgoing());
    assert(b.get("B1") == null);
    var c = new Document();
    c.load(a.snapshot());
    assert(c.get("A1") == a.get("A1"));
    assert(c.keys().size == 1);
}

void test_document_update_diff() {
    var a = new Document();
    var b = new Document();
    var cur = new Gee.HashMap<string, string>();
    cur["s1"] = "one";
    cur["s2"] = "two";
    a.update(cur);
    b.merge("a", a.take_outgoing());
    cur.unset("s1");
    cur["s2"] = "TWO";
    assert(a.update(cur) == 2);
    var seen = new Gee.ArrayList<string>();
    b.changed.connect((k, v, who) => seen.add(k));
    b.merge("a", a.take_outgoing());
    assert(b.get("s1") == null);
    assert(b.get("s2") == "TWO");
    assert(seen.size == 2);
}


void test_text_binding_diff() {
    int start, removed;
    string inserted;
    TextBinding.diff("hello world", "hello brave world", out start, out removed, out inserted);
    assert(start == 6 && removed == 0 && inserted == "brave ");
    TextBinding.diff("caff\u00e8 latte", "caff\u00e8 nero", out start, out removed, out inserted);
    assert(start == 6 && removed == 5 && inserted == "nero");
    TextBinding.diff("aaa", "aa", out start, out removed, out inserted);
    assert(removed == 1 && inserted == "");
}

void test_text_binding_roundtrip() {
    string doc_a = "line one\nline two\n";
    string doc_b = doc_a;
    var ta = new Text(doc_a);
    var tb = new Text(doc_b);
    var ba = new TextBinding(ta, () => doc_a, (t, who) => doc_a = t);
    var bb = new TextBinding(tb, () => doc_b, (t, who) => doc_b = t);
    doc_a = "line one!\nline two\n";
    ba.local_changed();
    doc_b = "line one\nline two, edited\n";
    bb.local_changed();
    string oa = ta.take_outgoing();
    string ob = tb.take_outgoing();
    doc_b = "line one\nline two, edited\nthree\n";
    tb.merge("a", oa);
    ta.merge("b", ob);
    ta.merge("b", tb.take_outgoing());
    var loop = new MainLoop();
    Timeout.add(50, () => { loop.quit(); return false; });
    loop.run();
    assert(doc_a == "line one!\nline two, edited\nthree\n");
    assert(doc_b == doc_a);
}


void test_units_binding_reencoding() {
    var model_a = new Gee.HashMap<string, string>();
    model_a["t1"] = "{\"done\":false,\"title\":\"Milk\"}";
    var a = new Document();
    a.load_values(model_a);
    var b = new Document();
    b.load(a.snapshot());
    var model_b = new Gee.HashMap<string, bool>();
    model_b["t1"] = false;
    var bind_b = new UnitsBinding(b, () => {
        var m = new Gee.HashMap<string, string>();
        foreach (var e in model_b.entries) m[e.key] = "{ \"title\": \"Milk\", \"done\": %s }".printf(e.value.to_string());
        return m;
    }, (changed, who) => {
        foreach (var e in changed.entries) model_b[e.key] = e.value != null && e.value.contains("true");
    });
    bind_b.adopt_local();
    bind_b.local_changed();
    assert(b.take_outgoing() == null);
    a.set("t1", "{\"done\":true,\"title\":\"Milk\"}");
    b.merge("a", a.take_outgoing());
    assert(model_b["t1"] == true);
    bind_b.local_changed();
    assert(b.take_outgoing() == null);
}

Record new_record(string body) {
    var r = new Record();
    r.add("body", new Text(body));
    r.add("fields", new Document());
    return r;
}

void test_record_routes_parts() {
    var a = new_record("Dear team");
    var b = new_record("Dear team");
    a.text("body").insert(9, ", hello");
    a.document("fields").set("subject", "Plan");
    b.text("body").insert(0, ">");
    b.document("fields").set("to", "ada@example.org");
    string from_a = a.take_outgoing();
    string from_b = b.take_outgoing();
    assert(a.text("body").take_outgoing() == null);
    b.merge("a", from_a);
    a.merge("b", from_b);
    assert(a.text("body").to_string() == ">Dear team, hello");
    assert(b.text("body").to_string() == a.text("body").to_string());
    assert(b.document("fields").get("subject") == "Plan");
    assert(a.document("fields").get("to") == "ada@example.org");
}

void test_record_snapshot() {
    var a = new_record("abc");
    a.text("body").insert(3, "d");
    a.document("fields").set("subject", "S");
    var b = new_record("");
    b.load(a.snapshot());
    assert(b.text("body").to_string() == "abcd");
    assert(b.document("fields").get("subject") == "S");
    a.take_outgoing();
    a.text("body").insert(0, "x");
    b.merge("a", a.take_outgoing());
    assert(b.text("body").to_string() == "xabcd");
}

void test_record_bindings() {
    var a = new_record("hi");
    var b = new_record("hi");
    string shown = "hi";
    string author = "";
    var binding = new TextBinding(b.text("body"), () => shown, (text, who) => {
        shown = text;
        author = who;
    });
    a.text("body").insert(2, " there");
    b.merge("ada", a.take_outgoing());
    assert(shown == "hi there");
    assert(author == "ada");
    shown = "oh hi there";
    binding.local_changed();
    a.merge("b", b.take_outgoing());
    assert(a.text("body").to_string() == "oh hi there");
}

File scratch_dir(string name) {
    try {
        return File.new_for_path(DirUtils.make_tmp("collab-" + name + "-XXXXXX"));
    } catch (Error e) {
        error(e.message);
    }
}

void link_shares(out FileShare host, out FileShare guest) {
    FileShare? h = null;
    FileShare? g = null;
    h = new FileShare((data) => Idle.add(() => {
        g.handle("Host", data);
        return Source.REMOVE;
    }));
    g = new FileShare((data) => Idle.add(() => {
        h.handle("Guest", data);
        return Source.REMOVE;
    }));
    host = h;
    guest = g;
}

void test_file_share_fetch_and_upload() {
    FileShare host, guest;
    link_shares(out host, out guest);
    var folder = scratch_dir("host");
    var away = scratch_dir("guest");
    var big = new uint8[FileShare.CHUNK * 2 + 17];
    for (int i = 0; i < big.length; i++) big[i] = (uint8) (i * 7);
    try {
        folder.get_child("docs").make_directory();
        FileUtils.set_data(folder.get_child("docs").get_child("plan.bin").get_path(), big);
        FileUtils.set_contents(folder.get_child("empty.txt").get_path(), "");
        FileUtils.set_contents(away.get_child("secret").get_path(), "outside");
        FileUtils.symlink(away.get_child("secret").get_path(), folder.get_child("link").get_path());
    } catch (Error e) {
        error(e.message);
    }
    host.serve(folder);
    var loop = new MainLoop();
    Error? failure = null;
    string[] refused = {};
    guest.fetch.begin("docs/plan.bin", away.get_child("plan.bin"), null, (o, r) => {
        try {
            guest.fetch.end(r);
        } catch (Error e) {
            failure = e;
        }
        guest.fetch.begin("empty.txt", away.get_child("empty.txt"), null, (o2, r2) => {
            try {
                guest.fetch.end(r2);
            } catch (Error e) {
                failure = e;
            }
            guest.fetch.begin("link", away.get_child("link"), null, (o3, r3) => {
                try {
                    guest.fetch.end(r3);
                } catch (Error e) {
                    refused += "link";
                }
                guest.fetch.begin("docs", away.get_child("docs"), null, (o4, r4) => {
                    try {
                        guest.fetch.end(r4);
                    } catch (Error e) {
                        refused += "dir";
                    }
                    loop.quit();
                });
            });
        });
    });
    loop.run();
    if (failure != null) error(failure.message);
    assert(refused.length == 2);
    assert(!away.get_child("link").query_exists());
    uint8[] got;
    try {
        FileUtils.get_data(away.get_child("plan.bin").get_path(), out got);
    } catch (Error e) {
        error(e.message);
    }
    assert(got.length == big.length);
    assert(Memory.cmp(got, big, big.length) == 0);
    assert(away.get_child("empty.txt").query_exists());

    string stored = "";
    host.uploaded.connect((path, author) => {
        stored = author + ":" + path;
        loop.quit();
    });
    guest.upload.begin(away.get_child("plan.bin"), "inbox/plan.bin", false, null, (o, r) => {
        try {
            guest.upload.end(r);
        } catch (Error e) {
            error(e.message);
        }
    });
    Timeout.add(1500, () => {
        loop.quit();
        return Source.REMOVE;
    });
    loop.run();
    assert(stored == "");
    host.accept_uploads = true;
    guest.upload.begin(away.get_child("plan.bin"), "inbox/plan.bin", false, null, (o, r) => {
        try {
            guest.upload.end(r);
        } catch (Error e) {
            error(e.message);
        }
    });
    loop.run();
    assert(stored == "Guest:inbox/plan.bin");
    try {
        FileUtils.get_data(folder.get_child("inbox").get_child("plan.bin").get_path(), out got);
    } catch (Error e) {
        error(e.message);
    }
    assert(Memory.cmp(got, big, big.length) == 0);
}

void test_file_share_paths() {
    assert(FileShare.valid_path("a/b.txt"));
    assert(!FileShare.valid_path("../a"));
    assert(!FileShare.valid_path("a/../../b"));
    assert(!FileShare.valid_path("/etc/passwd"));
    assert(!FileShare.valid_path("a//b"));
    assert(!FileShare.valid_path(""));
}

void test_shared_folder_listing() {
    var folder = scratch_dir("folder");
    try {
        folder.get_child("photos").make_directory();
        FileUtils.set_contents(folder.get_child("photos").get_child("sea.jpg").get_path(), "jpeg");
        FileUtils.set_contents(folder.get_child("notes.txt").get_path(), "hello");
        FileUtils.set_contents(folder.get_child(".notes.txt.part-1234abcd").get_path(), "half");
        FileUtils.symlink("/etc/passwd", folder.get_child("passwd").get_path());
    } catch (Error e) {
        error(e.message);
    }
    var shared = SharedFolder.host(folder, false);
    var loop = new MainLoop();
    Gee.List<Singularity.Accounts.CloudEntry> top = null;
    Gee.List<Singularity.Accounts.CloudEntry> photos = null;
    shared.list.begin("", null, (o, r) => {
        try {
            top = shared.list.end(r);
        } catch (Error e) {
            error(e.message);
        }
        shared.list.begin("photos", null, (o2, r2) => {
            try {
                photos = shared.list.end(r2);
            } catch (Error e) {
                error(e.message);
            }
            loop.quit();
        });
    });
    loop.run();
    assert(top.size == 2);
    assert(top[0].name == "photos" && top[0].is_folder);
    assert(top[1].name == "notes.txt" && top[1].size == 5);
    assert(photos.size == 1 && photos[0].id == "photos/sea.jpg");

    bool seen = false;
    shared.changed.connect(() => {
        if (seen) return;
        seen = true;
        loop.quit();
    });
    try {
        FileUtils.set_contents(folder.get_child("photos").get_child("hill.jpg").get_path(), "jpeg");
    } catch (Error e) {
        error(e.message);
    }
    Timeout.add(5000, () => {
        loop.quit();
        return Source.REMOVE;
    });
    loop.run();
    assert(seen);
    shared.list.begin("photos", null, (o, r) => {
        try {
            photos = shared.list.end(r);
        } catch (Error e) {
            error(e.message);
        }
        loop.quit();
    });
    loop.run();
    assert(photos.size == 2);
}

void test_file_share_single() {
    FileShare host, guest;
    link_shares(out host, out guest);
    var folder = scratch_dir("single");
    try {
        FileUtils.set_contents(folder.get_child("book.pdf").get_path(), "%PDF-1.7 tiny");
        FileUtils.set_contents(folder.get_child("private.txt").get_path(), "secret");
    } catch (Error e) {
        error(e.message);
    }
    host.serve_file(folder.get_child("book.pdf"), "Shared Book.pdf");
    var away = scratch_dir("single-guest");
    var loop = new MainLoop();
    string result = "";
    guest.fetch.begin("Shared Book.pdf", away.get_child("a.pdf"), null, (o, r) => {
        try {
            guest.fetch.end(r);
            result += "ok";
        } catch (Error e) {
            result += "fail";
        }
        guest.fetch.begin("private.txt", away.get_child("b.txt"), null, (o2, r2) => {
            try {
                guest.fetch.end(r2);
                result += "+leak";
            } catch (Error e) {
                result += "+refused";
            }
            loop.quit();
        });
    });
    loop.run();
    assert(result == "ok+refused");
    string text;
    try {
        FileUtils.get_contents(away.get_child("a.pdf").get_path(), out text);
    } catch (Error e) {
        error(e.message);
    }
    assert(text == "%PDF-1.7 tiny");
}

void test_play_together_clock() {
    var play = new PlayTogether("Video", "Film", true);
    bool playing;
    int64 position;
    double rate;
    assert(!play.current(out playing, out position, out rate));
    play.report(false, 42000);
    assert(play.current(out playing, out position, out rate));
    assert(!playing && position == 42000);
    play.report(true, 1000, 2.0);
    Thread.usleep(300000);
    assert(play.current(out playing, out position, out rate));
    assert(playing && rate == 2.0);
    assert(position >= 1550 && position <= 1900);
    play.report(true, 1700, 2.0);
    assert(play.current(out playing, out position, out rate));
    assert(position >= 1550 && position <= 1900);
    assert(!PlayTogether.needs_seek(10000, 10800));
    assert(PlayTogether.needs_seek(10000, 12000));
    assert(PlayTogether.is_remote_uri("https://example.org/a.mp4"));
    assert(!PlayTogether.is_remote_uri("file:///home/a.mp4"));
}

int main(string[] args) {
    Test.init(ref args);
    Test.add_func("/collab/text-converges", test_text_converges);
    Test.add_func("/collab/text-events", test_text_events_match_content);
    Test.add_func("/collab/text-snapshot", test_text_snapshot);
    Test.add_func("/collab/document-lww", test_document_lww);
    Test.add_func("/collab/document-update", test_document_update_diff);
    Test.add_func("/collab/binding-diff", test_text_binding_diff);
    Test.add_func("/collab/binding-roundtrip", test_text_binding_roundtrip);
    Test.add_func("/collab/units-reencoding", test_units_binding_reencoding);
    Test.add_func("/collab/record-routes", test_record_routes_parts);
    Test.add_func("/collab/record-snapshot", test_record_snapshot);
    Test.add_func("/collab/record-bindings", test_record_bindings);
    Test.add_func("/collab/file-share", test_file_share_fetch_and_upload);
    Test.add_func("/collab/file-share-paths", test_file_share_paths);
    Test.add_func("/collab/file-share-single", test_file_share_single);
    Test.add_func("/collab/shared-folder-listing", test_shared_folder_listing);
    Test.add_func("/collab/play-together-clock", test_play_together_clock);
    return Test.run();
}
