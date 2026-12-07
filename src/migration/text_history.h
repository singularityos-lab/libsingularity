#pragma once

#include <sit/sit.h>

G_BEGIN_DECLS

gboolean singularity_migration_text_history_available(void);
GVariant *singularity_migration_save_buffer_history(SitTextBuffer *buffer);
gboolean singularity_migration_restore_buffer_history(SitTextBuffer *buffer, GVariant *history);
GVariant *singularity_migration_save_text_history(SitText *text);
gboolean singularity_migration_restore_text_history(SitText *text, GVariant *history);

G_END_DECLS
