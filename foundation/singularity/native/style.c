#pragma clang diagnostic ignored "-Wc23-extensions"

static const char structure[] = {
#embed "../../../src/style/style.css"
    , 0
};

static const char light[] = {
#embed "../../../src/style/style.light.css"
    , 0
};

static const char dark[] = {
#embed "../../../src/style/style.dark.css"
    , 0
};

static const char button_defaults[] = {
#embed "../../../src/style/button-defaults.css"
    , 0
};

static const char singularity_button[] = {
#embed "../../../src/style/singularity-button.css"
    , 0
};

static const char high_contrast[] = {
#embed "../../../src/style/high-contrast.css"
    , 0
};

const char *
singularity_embedded_style(int which)
{
    switch (which) {
    case 0:
        return structure;
    case 1:
        return light;
    case 2:
        return dark;
    case 3:
        return button_defaults;
    case 4:
        return singularity_button;
    case 5:
        return high_contrast;
    default:
        return "";
    }
}
