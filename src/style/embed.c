#pragma clang diagnostic ignored "-Wc23-extensions"

static const char structure[] = {
#embed "style.css"
    , 0
};

static const char light[] = {
#embed "style.light.css"
    , 0
};

static const char dark[] = {
#embed "style.dark.css"
    , 0
};

static const char button_defaults[] = {
#embed "button-defaults.css"
    , 0
};

static const char singularity_button[] = {
#embed "singularity-button.css"
    , 0
};

static const char high_contrast[] = {
#embed "high-contrast.css"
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
