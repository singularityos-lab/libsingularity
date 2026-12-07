#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    float *data;
    uint64_t length;
} floats;

static floats *from_handle(uint64_t handle) {
    return (floats *)(uintptr_t)handle;
}

uint64_t singularity_floats_new(uint64_t length) {
    floats *list = calloc(1, sizeof(floats));
    if (list == NULL) {
        return 0;
    }
    if (length > 0) {
        list->data = calloc(length, sizeof(float));
        if (list->data == NULL) {
            free(list);
            return 0;
        }
    }
    list->length = length;
    return (uint64_t)(uintptr_t)list;
}

void singularity_floats_free(uint64_t handle) {
    floats *list = from_handle(handle);
    if (list == NULL) {
        return;
    }
    free(list->data);
    free(list);
}

uint64_t singularity_floats_length(uint64_t handle) {
    floats *list = from_handle(handle);
    return list == NULL ? 0 : list->length;
}

double singularity_floats_at(uint64_t handle, uint64_t index) {
    floats *list = from_handle(handle);
    if (list == NULL || index >= list->length) {
        return 0.0;
    }
    return list->data[index];
}

void singularity_floats_set(uint64_t handle, uint64_t index, double value) {
    floats *list = from_handle(handle);
    if (list != NULL && index < list->length) {
        list->data[index] = (float)value;
    }
}

void singularity_floats_fill(uint64_t handle, double value) {
    floats *list = from_handle(handle);
    if (list == NULL) {
        return;
    }
    for (uint64_t i = 0; i < list->length; i++) {
        list->data[i] = (float)value;
    }
}

void singularity_floats_copy_range(
    uint64_t target,
    uint64_t at,
    uint64_t source,
    uint64_t from,
    uint64_t count
) {
    floats *dst = from_handle(target);
    floats *src = from_handle(source);
    if (dst == NULL || src == NULL) {
        return;
    }
    if (from > src->length || at > dst->length) {
        return;
    }
    if (count > src->length - from) {
        count = src->length - from;
    }
    if (count > dst->length - at) {
        count = dst->length - at;
    }
    memmove(dst->data + at, src->data + from, count * sizeof(float));
}

double singularity_floats_round(double value) {
    return (float)value;
}

const float *singularity_floats_data(uint64_t handle) {
    floats *list = from_handle(handle);
    return list == NULL ? NULL : list->data;
}

float *singularity_floats_mutable_data(uint64_t handle) {
    floats *list = from_handle(handle);
    return list == NULL ? NULL : list->data;
}

float *singularity_floats_address(uint64_t handle, uint64_t index) {
    floats *list = from_handle(handle);
    if (list == NULL || index > list->length) {
        return NULL;
    }
    return list->data + index;
}
