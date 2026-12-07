using Sit;

private Graphene.Rect rect(float x, float y, float w, float h) {
    var r = Graphene.Rect();
    r.init(x, y, w, h);
    return r;
}

private double score(Graphene.Rect a, Graphene.Rect b, DirectionType d) {
    double s;
    if (!Singularity.Widgets.SpatialFocus.score_for(a, b, d, out s)) return -1;
    return s;
}

private void test_direction_filter() {
    var origin = rect(100, 100, 50, 50);
    assert(score(origin, rect(200, 100, 50, 50), DirectionType.RIGHT) >= 0);
    assert(score(origin, rect(0, 100, 50, 50), DirectionType.RIGHT) < 0);
    assert(score(origin, rect(0, 100, 50, 50), DirectionType.LEFT) >= 0);
    assert(score(origin, rect(100, 200, 50, 50), DirectionType.DOWN) >= 0);
    assert(score(origin, rect(100, 0, 50, 50), DirectionType.DOWN) < 0);
    assert(score(origin, rect(100, 0, 50, 50), DirectionType.UP) >= 0);
}

private void test_prefers_aligned_row() {
    var origin = rect(100, 100, 100, 60);
    double same_row = score(origin, rect(400, 100, 100, 60), DirectionType.RIGHT);
    double diagonal = score(origin, rect(240, 260, 100, 60), DirectionType.RIGHT);
    assert(same_row >= 0 && diagonal >= 0);
    assert(same_row < diagonal);
}

private void test_down_picks_column() {
    var origin = rect(600, 100, 100, 60);
    double under = score(origin, rect(560, 300, 400, 160), DirectionType.DOWN);
    double far_left = score(origin, rect(0, 300, 400, 160), DirectionType.DOWN);
    assert(under < far_left);
}

private void test_wide_to_narrow() {
    var hero = rect(64, 80, 1792, 400);
    double first = score(hero, rect(56, 540, 140, 140), DirectionType.DOWN);
    double fifth = score(hero, rect(1000, 540, 140, 140), DirectionType.DOWN);
    assert(first >= 0 && fifth >= 0);
}

public static int main(string[] args) {
    Test.init(ref args);
    Test.add_func("/spatial-focus/direction", test_direction_filter);
    Test.add_func("/spatial-focus/aligned-row", test_prefers_aligned_row);
    Test.add_func("/spatial-focus/down-column", test_down_picks_column);
    Test.add_func("/spatial-focus/wide-to-narrow", test_wide_to_narrow);
    return Test.run();
}
