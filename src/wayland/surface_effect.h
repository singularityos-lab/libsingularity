#ifndef SINGULARITY_SURFACE_EFFECT_H
#define SINGULARITY_SURFACE_EFFECT_H

#include <sit/sit.h>
#include <stdint.h>

void singularity_surface_effect_set(SitWidget *widget, uint32_t mode,
	int x, int y, int width, int height, uint32_t strength);

gboolean singularity_surface_effect_set_card(SitWidget *window, SitWidget *bin,
    SitWidget *card, SitTransform *transform, uint32_t mode, uint32_t strength,
    gboolean visible);

gboolean singularity_widget_get_border_box(SitWidget *widget, SitRoundedRect *box);

gboolean singularity_surface_effect_set_frame(SitWidget *window, SitWidget *frame,
    uint32_t mode, uint32_t strength);

gboolean singularity_surface_effect_set_shapes(SitWidget *window, SitWidget **shapes,
    int n_shapes, uint32_t mode, uint32_t strength);

gboolean singularity_window_set_border_widget(SitWindow *window, SitWidget *frame);

gboolean singularity_widget_set_visual_transform(SitWidget *widget, SitTransform *transform);

gboolean singularity_widget_set_visual_opacity(SitWidget *widget, double opacity);
gboolean singularity_widget_set_visual_clip(SitWidget *widget, const SitRoundedRect *clip);

gboolean singularity_glass_supported(void);
gboolean singularity_widget_glass_accelerated(SitWidget *widget);
gboolean singularity_widget_set_glass(SitWidget *widget, gboolean enabled, float blur,
		float refraction, float bezel, float zoom, float saturation, float opacity);
gboolean singularity_snapshot_append_glass(SitSnapshot *snapshot, const SitRoundedRect *shape,
		float blur, float refraction, float bezel, float zoom, float saturation, float opacity);

#endif
