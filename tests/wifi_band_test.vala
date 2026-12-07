using Singularity;

void test_channels_follow_the_frequency() {
    assert(WifiBand.channel(2412) == 1);
    assert(WifiBand.channel(2427) == 4);
    assert(WifiBand.channel(2484) == 14);
    assert(WifiBand.channel(5180) == 36);
    assert(WifiBand.channel(5825) == 165);
    assert(WifiBand.channel(5955) == 1);
    assert(WifiBand.channel(6115) == 33);
    assert(WifiBand.channel(0) == 0);
}

void test_bands_are_named() {
    assert(WifiBand.name(2427) == "2.4 GHz");
    assert(WifiBand.name(5180) == "5 GHz");
    assert(WifiBand.name(6115) == "6 GHz");
    assert(WifiBand.name(0) == "");
    assert(WifiBand.describe(5180) == "5 GHz, channel 36");
    assert(WifiBand.describe(0) == "");
}

int main(string[] args) {
    Test.init(ref args);
    Test.add_func("/wifi-band/channel", test_channels_follow_the_frequency);
    Test.add_func("/wifi-band/name", test_bands_are_named);
    return Test.run();
}
