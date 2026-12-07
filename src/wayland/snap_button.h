#ifndef SINGULARITY_SNAP_BUTTON_H
#define SINGULARITY_SNAP_BUTTON_H

#include <sit/sit.h>

gboolean singularity_snap_button_available(SitWidget *widget);
void singularity_snap_button_enter(SitWidget *widget);
void singularity_snap_button_leave(SitWidget *widget);

#endif
