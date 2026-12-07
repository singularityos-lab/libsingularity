#define _GNU_SOURCE
#include <sched.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct {
    uint8_t *data;
    uint64_t length;
} octets;

static octets *from_handle(uint64_t handle) {
    return (octets *)(uintptr_t)handle;
}

uint64_t singularity_octets_new(uint64_t length) {
    octets *list = calloc(1, sizeof(octets));
    if (list == NULL) {
        return 0;
    }
    list->data = calloc(length == 0 ? 1 : length, 1);
    if (list->data == NULL) {
        free(list);
        return 0;
    }
    list->length = length;
    return (uint64_t)(uintptr_t)list;
}

void singularity_octets_free(uint64_t handle) {
    octets *list = from_handle(handle);
    if (list == NULL) {
        return;
    }
    free(list->data);
    free(list);
}

uint64_t singularity_octets_length(uint64_t handle) {
    octets *list = from_handle(handle);
    return list == NULL ? 0 : list->length;
}

uint32_t singularity_octets_at(uint64_t handle, uint64_t index) {
    octets *list = from_handle(handle);
    if (list == NULL || index >= list->length) {
        return 0;
    }
    return list->data[index];
}

void singularity_octets_set(uint64_t handle, uint64_t index, uint32_t value) {
    octets *list = from_handle(handle);
    if (list != NULL && index < list->length) {
        list->data[index] = (uint8_t)value;
    }
}

uint8_t *singularity_octets_data(uint64_t handle) {
    octets *list = from_handle(handle);
    return list == NULL ? NULL : list->data;
}

int32_t singularity_cpu_count(void) {
    cpu_set_t set;
    CPU_ZERO(&set);
    if (sched_getaffinity(0, sizeof(set), &set) == 0) {
        int count = CPU_COUNT(&set);
        if (count > 0) {
            return count;
        }
    }
    long online = sysconf(_SC_NPROCESSORS_ONLN);
    return online > 0 ? (int32_t)online : 1;
}
