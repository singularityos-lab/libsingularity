using Singularity;

const string CATALOG = """[
  {"id": "a/book", "match": {"compatible": ["vendor,book"]},
   "inner": {"size": "2208x1840"}, "cover": {"size": "2092x1080"}},
  {"id": "b/flip", "match": {"product": ["Flip Laptop"]},
   "inner": {"connector": "eDP-1"}, "hinge": "splits-short-side"}
]""";

void test_postures_from_the_lid_alone() {
    assert(Fold.posture_for(true, -1, false) == FoldPosture.CLOSED);
    assert(Fold.posture_for(false, -1, false) == FoldPosture.FLAT);
}

void test_postures_from_the_hinge_angle() {
    assert(Fold.posture_for(false, 10, false) == FoldPosture.CLOSED);
    assert(Fold.posture_for(false, 90, false) == FoldPosture.HALF_OPEN);
    assert(Fold.posture_for(false, 175, false) == FoldPosture.FLAT);
    assert(Fold.posture_for(false, 260, false) == FoldPosture.TENT);
    assert(Fold.posture_for(false, 355, false) == FoldPosture.FOLDED_BACK);
    assert(Fold.posture_for(false, 190, false) == FoldPosture.FLAT);
    assert(Fold.posture_for(false, -1, true) == FoldPosture.FOLDED_BACK);
    assert(Fold.posture_for(false, 260, true) == FoldPosture.TENT);
    assert(Fold.posture_for(true, -1, true) == FoldPosture.CLOSED);
    assert(FoldPosture.TENT.is_tablet() && FoldPosture.FOLDED_BACK.is_tablet());
    assert(!FoldPosture.HALF_OPEN.is_tablet() && !FoldPosture.FLAT.is_tablet());
    assert(Fold.posture_for(true, 90, false) == FoldPosture.CLOSED);
}

void test_picks_the_entry_of_the_running_device() {
    var book = FoldDescription.pick(CATALOG, { "vendor,book", "vendor,soc" }, "");
    assert(book != null && book.id == "a/book");
    var flip = FoldDescription.pick(CATALOG, {}, "Flip Laptop");
    assert(flip != null && flip.id == "b/flip");
    assert(FoldDescription.pick(CATALOG, { "vendor,other" }, "Other") == null);
    assert(FoldDescription.pick("not json", { "vendor,book" }, "") == null);
}

void test_a_single_entry_without_match_applies() {
    var only = FoldDescription.pick("""{"inner": {"connector": "DSI-2"}}""", {}, "");
    assert(only != null);
    assert(only.is_inner("DSI-2", 100, 100));
    assert(only.is_cover("DSI-1", 1080, 2400));
    assert(!only.is_cover("HDMI-A-1", 1920, 1080));
}

void test_screens_match_in_any_rotation() {
    var book = FoldDescription.pick(CATALOG, { "vendor,book" }, "");
    assert(book.is_inner("Unknown-1", 2208, 1840));
    assert(book.is_inner("Unknown-1", 1840, 2208));
    assert(!book.is_inner("Unknown-2", 2092, 1080));
    assert(book.is_cover("Unknown-2", 1080, 2092));
    assert(!book.is_cover("Unknown-1", 2208, 1840));
}

void test_hinge_direction_follows_rotation() {
    var book = FoldDescription.pick(CATALOG, { "vendor,book" }, "");
    assert(book.hinge_is_vertical(2208, 1840));
    assert(!book.hinge_is_vertical(1840, 2208));
    var flip = FoldDescription.pick(CATALOG, {}, "Flip Laptop");
    assert(!flip.hinge_is_vertical(2560, 1600));
}

void test_convertibles_come_from_the_catalog_or_the_chassis() {
    var flip = FoldDescription.pick("""{"inner": {"connector": "builtin"}, "kind": "convertible"}""", {}, "");
    assert(flip != null && flip.convertible);
    assert(flip.is_inner("eDP-1", 1920, 1200));
    assert(!flip.is_inner("HDMI-A-1", 1920, 1080));
    assert(!flip.is_cover("eDP-1", 1920, 1200));
    var generic = FoldDescription.for_convertible();
    assert(generic.convertible && generic.is_inner("eDP-2", 2560, 1600));
    assert(Fold.is_convertible_chassis("31") && Fold.is_convertible_chassis("32"));
    assert(!Fold.is_convertible_chassis("10") && !Fold.is_convertible_chassis(""));
    var book = FoldDescription.pick(CATALOG, {"vendor,book"}, "");
    assert(book != null && !book.convertible);
}

void test_the_shipped_catalog_parses() {
    string contents;
    try {
        FileUtils.get_contents(Environment.get_variable("FOLD_CATALOG_FILE"), out contents);
    } catch (Error e) {
        assert_not_reached();
    }
    var fold = FoldDescription.pick(contents, { "google,felix", "google,gs201" }, "");
    assert(fold != null && fold.is_inner("Unknown-1", 2208, 1840));
    assert(fold.is_cover("Unknown-2", 1080, 2092));
}

void test_flip_phones_are_clamshells() {
    string contents;
    try {
        FileUtils.get_contents(Environment.get_variable("FOLD_CATALOG_FILE"), out contents);
    } catch (Error e) {
        assert_not_reached();
    }
    var five = FoldDescription.pick(contents, { "samsung,b5q", "qcom,sm8550" }, "");
    assert(five != null && five.id == "samsung/galaxy-z-flip5" && five.clamshell && !five.convertible);
    assert(five.is_inner("DSI-1", 1080, 2640) && five.is_cover("DSI-2", 720, 748));
    assert(!five.hinge_is_vertical(1080, 2640));
    assert(five.hinge_is_vertical(2640, 1080));
    var six = FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Flip6");
    assert(six != null && six.id == "samsung/galaxy-z-flip6");
    var fe = FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Flip7 FE (SM-F761B)");
    assert(fe != null && fe.id == "samsung/galaxy-z-flip7-fe" && fe.is_cover("DSI-2", 720, 748));
    var seven = FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Flip7 (SM-F766B)");
    assert(seven != null && seven.id == "samsung/galaxy-z-flip7" && seven.is_inner("DSI-1", 2520, 1080));
    assert(seven.is_cover("DSI-2", 948, 1048) && !seven.is_cover("DSI-1", 1080, 2520));
    var eight = FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Flip8");
    assert(eight != null && eight.id == "samsung/galaxy-z-flip8");
    assert(FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Flip50") == null);
    assert(FoldDescription.pick(contents, {}, "", "Samsung Galaxy Z Fold5") == null);
    var pixel = FoldDescription.pick(contents, { "google,felix" }, "");
    assert(pixel != null && !pixel.clamshell);
}

void test_models_match_whole_names() {
    assert(FoldDescription.model_matches("Samsung Galaxy Z Flip7", "Samsung Galaxy Z Flip7"));
    assert(FoldDescription.model_matches("Samsung Galaxy Z Flip7 FE", "Samsung Galaxy Z Flip7"));
    assert(!FoldDescription.model_matches("Samsung Galaxy Z Flip70", "Samsung Galaxy Z Flip7"));
    assert(!FoldDescription.model_matches("Samsung Galaxy Z Flip7", ""));
}

void test_the_fold_splits_top_and_bottom() {
    int top, y, h;
    Singularity.Widgets.HingeSplit.split(2640, 300, false, true, 1320, out top, out y, out h);
    assert(top == 1320 && y == 1320 && h == 1320);
    Singularity.Widgets.HingeSplit.split(2640, 300, false, false, 0, out top, out y, out h);
    assert(top == 2340 && y == 2340 && h == 300);
    Singularity.Widgets.HingeSplit.split(2640, 300, true, false, 0, out top, out y, out h);
    assert(top == 2640 && y == 2340 && h == 300);
    Singularity.Widgets.HingeSplit.split(200, 300, false, false, 0, out top, out y, out h);
    assert(top == 0 && y == 0 && h == 200);
}

int main(string[] args) {
    Test.init(ref args);
    Test.add_func("/fold/lid", test_postures_from_the_lid_alone);
    Test.add_func("/fold/angle", test_postures_from_the_hinge_angle);
    Test.add_func("/fold/pick", test_picks_the_entry_of_the_running_device);
    Test.add_func("/fold/single", test_a_single_entry_without_match_applies);
    Test.add_func("/fold/rotation", test_screens_match_in_any_rotation);
    Test.add_func("/fold/hinge", test_hinge_direction_follows_rotation);
    Test.add_func("/fold/convertible", test_convertibles_come_from_the_catalog_or_the_chassis);
    Test.add_func("/fold/catalog", test_the_shipped_catalog_parses);
    Test.add_func("/fold/clamshell", test_flip_phones_are_clamshells);
    Test.add_func("/fold/model", test_models_match_whole_names);
    Test.add_func("/fold/hinge-split", test_the_fold_splits_top_and_bottom);
    return Test.run();
}
