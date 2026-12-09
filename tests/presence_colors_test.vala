void test_stable_per_device () {
    assert (Singularity.PresenceColors.for_id ("screen-a") == Singularity.PresenceColors.for_id ("screen-a"));
}

void test_inside_palette () {
    string[] ids = { "", "a", "screen-a", "d8f2c1e0-77", "Pixel" };
    foreach (var id in ids) {
        assert (Singularity.PresenceColors.for_id (id) in Singularity.PresenceColors.PALETTE);
        assert (Singularity.PresenceColors.random () in Singularity.PresenceColors.PALETTE);
    }
}

void test_rgba_matches_hex () {
    var color = Singularity.PresenceColors.rgba_for_id ("screen-a");
    var expected = Sit.RGBA ();
    expected.parse (Singularity.PresenceColors.for_id ("screen-a"));
    assert (color.equal (expected));
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/presence-colors/stable", test_stable_per_device);
    Test.add_func ("/presence-colors/palette", test_inside_palette);
    Test.add_func ("/presence-colors/rgba", test_rgba_matches_hex);
    return Test.run ();
}
