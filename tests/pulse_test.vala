using Singularity.Pulse;

Point[] circle(double cx, double cy, double r, int n, double start = 0.0) {
    Point[] pts = {};
    for (int i = 0; i <= n; i++) {
        double a = start + 2.0 * Math.PI * i / n;
        pts += Point(cx + r * Math.cos(a), cy + r * Math.sin(a));
    }
    return pts;
}

Point[] polyline(double[] coords, int per_segment) {
    Point[] pts = {};
    for (int i = 0; i + 3 < coords.length; i += 2) {
        for (int k = 0; k < per_segment; k++) {
            double t = (double) k / per_segment;
            pts += Point(coords[i] + t * (coords[i + 2] - coords[i]), coords[i + 1] + t * (coords[i + 3] - coords[i + 1]));
        }
    }
    pts += Point(coords[coords.length - 2], coords[coords.length - 1]);
    return pts;
}

Point[] rotate(Point[] pts, double angle) {
    Point[] out = {};
    foreach (var p in pts) {
        out += Point(p.x * Math.cos(angle) - p.y * Math.sin(angle), p.x * Math.sin(angle) + p.y * Math.cos(angle));
    }
    return out;
}

Point[] jitter(Point[] pts, double amount) {
    var rand = new Rand.with_seed(7);
    Point[] out = {};
    foreach (var p in pts) {
        out += Point(p.x + rand.double_range(-amount, amount), p.y + rand.double_range(-amount, amount));
    }
    return out;
}

Gee.ArrayList<Gesture> library(Store store) {
    store.add("Cerchio", "app", "circle.desktop", "Cerchio", circle(0, 0, 100, 80));
    store.add("Destra", "app", "right.desktop", "Destra", polyline({ 0, 0, 300, 0 }, 40));
    store.add("Su", "app", "up.desktop", "Su", polyline({ 0, 0, 0, -300 }, 40));
    store.add("Elle", "app", "l.desktop", "Elle", polyline({ 0, 0, 0, 200, 120, 200 }, 30));
    store.add("Zeta", "app", "z.desktop", "Zeta", polyline({ 0, 0, 200, 0, 0, 200, 200, 200 }, 30));
    store.add("Vu", "app", "v.desktop", "Vu", polyline({ 0, 0, 100, 200, 200, 0 }, 30));
    return store.gestures;
}

string? best(Recognizer r, Point[] pts, Gee.List<Gesture> lib) {
    var m = r.recognize(pts, lib);
    return m == null ? null : m.gesture.name;
}

string dir;

int main(string[] args) {
    Test.init(ref args);
    try {
        dir = DirUtils.make_tmp("pulse-XXXXXX");
    } catch (Error e) {
        return 1;
    }

    Test.add_func("/pulse/recognize", () => {
        var store = new Store(Path.build_filename(dir, "a", "gestures.json"));
        var lib = library(store);
        var r = new Recognizer();
        assert(best(r, circle(500, 300, 30, 25), lib) == "Cerchio");
        assert(best(r, jitter(circle(10, 10, 220, 300), 6.0), lib) == "Cerchio");
        assert(best(r, polyline({ 50, 50, 140, 52 }, 6), lib) == "Destra");
        assert(best(r, polyline({ 50, 400, 48, 100 }, 90), lib) == "Su");
        assert(best(r, rotate(polyline({ 0, 0, 0, 90, 55, 90 }, 12), 0.25), lib) == "Elle");
        assert(best(r, jitter(polyline({ 0, 0, 400, 0, 0, 400, 400, 400 }, 50), 8.0), lib) == "Zeta");
        assert(best(r, polyline({ 0, 0, 60, 120, 120, 0 }, 9), lib) == "Vu");
        assert(best(r, rotate(polyline({ 0, 0, 0, 200, 120, 200 }, 30), Math.PI / 2), lib) != "Elle");
        assert(best(r, polyline({ 0, 0, 300, 0 }, 1), lib) == "Destra");
        assert(best(r, polyline({ 0, 0, 20, 0 }, 4), lib) == null);
        r.tolerance = 0.0;
        assert(best(r, polyline({ 0, 0, 200, 200 }, 20), lib) == null);
    });

    Test.add_func("/pulse/scribble", () => {
        var s = new ScribbleDetector();
        int64 t = 0;
        bool hit = false;
        double[] xs = { 0, 60, 0, 60, 0, 60, 0 };
        foreach (var x in xs) {
            for (int k = 0; k < 6; k++) {
                hit = s.feed(x + k * 0.1, 5, t) || hit;
                t += 15;
            }
        }
        assert(hit);
        s.reset();
        hit = false;
        t = 0;
        foreach (var p in polyline({ 0, 0, 200, 0, 0, 200, 200, 200 }, 20)) {
            hit = s.feed(p.x, p.y, t) || hit;
            t += 10;
        }
        assert(!hit);
        s.reset();
        hit = false;
        t = 0;
        foreach (var x in xs) {
            hit = s.feed(x, 0, t) || hit;
            t += 600;
        }
        assert(!hit);
    });

    Test.add_func("/pulse/store", () => {
        string path = Path.build_filename(dir, "b", "gestures.json");
        var store = new Store(path);
        var g = store.add("Cerchio", "app", "foot.desktop", "Apri Terminale", circle(0, 0, 100, 60));
        assert(g != null);
        assert(store.add("Punto", "app", "x", "x", { Point(0, 0), Point(1, 1) }) == null);
        store.rename(g.id, "  Anello ");
        assert(store.add_sample(g.id, circle(0, 0, 50, 30)));
        string data = store.serialize();
        var copy = new Store(Path.build_filename(dir, "c", "gestures.json"));
        copy.parse(data);
        assert(copy.gestures.size == 1);
        var c = copy.gestures[0];
        assert(c.name == "Anello" && c.action_label == "Apri Terminale" && c.samples.size == 2);
        assert(c.samples[0].points.length == Recognizer.SAMPLES);
        copy.remove(c.id);
        assert(copy.gestures.size == 0);
        copy.parse("{ broken");
        assert(copy.gestures.size == 0);
    });

    return Test.run();
}
