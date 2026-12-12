#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    double *data;
    uint64_t length;
    uint64_t capacity;
} numbers;

static numbers *from_handle(uint64_t handle) {
    return (numbers *)(uintptr_t)handle;
}

static int reserve(numbers *list, uint64_t wanted) {
    if (wanted <= list->capacity) {
        return 1;
    }
    uint64_t capacity = list->capacity < 8 ? 8 : list->capacity;
    while (capacity < wanted) {
        capacity *= 2;
    }
    double *data = realloc(list->data, capacity * sizeof(double));
    if (data == NULL) {
        return 0;
    }
    list->data = data;
    list->capacity = capacity;
    return 1;
}

uint64_t singularity_numbers_new(void) {
    numbers *list = calloc(1, sizeof(numbers));
    return (uint64_t)(uintptr_t)list;
}

void singularity_numbers_free(uint64_t handle) {
    numbers *list = from_handle(handle);
    if (list == NULL) {
        return;
    }
    free(list->data);
    free(list);
}

uint64_t singularity_numbers_length(uint64_t handle) {
    return from_handle(handle)->length;
}

const double *singularity_numbers_data(uint64_t handle) {
    return from_handle(handle)->data;
}

double singularity_numbers_at(uint64_t handle, uint64_t index) {
    numbers *list = from_handle(handle);
    if (index >= list->length) {
        return 0.0;
    }
    return list->data[index];
}

void singularity_numbers_set(uint64_t handle, uint64_t index, double value) {
    numbers *list = from_handle(handle);
    if (index < list->length) {
        list->data[index] = value;
    }
}

uint32_t singularity_numbers_push(uint64_t handle, double value) {
    numbers *list = from_handle(handle);
    if (!reserve(list, list->length + 1)) {
        return 0;
    }
    list->data[list->length] = value;
    list->length += 1;
    return 1;
}

uint32_t singularity_numbers_insert(uint64_t handle, uint64_t index, double value) {
    numbers *list = from_handle(handle);
    if (index > list->length || !reserve(list, list->length + 1)) {
        return 0;
    }
    memmove(list->data + index + 1, list->data + index, (list->length - index) * sizeof(double));
    list->data[index] = value;
    list->length += 1;
    return 1;
}

void singularity_numbers_remove(uint64_t handle, uint64_t index, uint64_t count) {
    numbers *list = from_handle(handle);
    if (index >= list->length) {
        return;
    }
    if (count > list->length - index) {
        count = list->length - index;
    }
    memmove(list->data + index, list->data + index + count, (list->length - index - count) * sizeof(double));
    list->length -= count;
}

void singularity_numbers_truncate(uint64_t handle, uint64_t length) {
    numbers *list = from_handle(handle);
    if (length < list->length) {
        list->length = length;
    }
}

uint32_t singularity_numbers_append(uint64_t handle, uint64_t source, uint64_t from, uint64_t to) {
    numbers *list = from_handle(handle);
    numbers *other = from_handle(source);
    if (to > other->length) {
        to = other->length;
    }
    if (from >= to) {
        return 1;
    }
    uint64_t count = to - from;
    if (!reserve(list, list->length + count)) {
        return 0;
    }
    memmove(list->data + list->length, other->data + from, count * sizeof(double));
    list->length += count;
    return 1;
}

void singularity_numbers_reverse(uint64_t handle, uint64_t stride) {
    numbers *list = from_handle(handle);
    if (stride == 0 || list->length < stride * 2) {
        return;
    }
    uint64_t blocks = list->length / stride;
    for (uint64_t low = 0, high = blocks - 1; low < high; low++, high--) {
        for (uint64_t k = 0; k < stride; k++) {
            double value = list->data[low * stride + k];
            list->data[low * stride + k] = list->data[high * stride + k];
            list->data[high * stride + k] = value;
        }
    }
}

static int compare_numbers(const void *left, const void *right) {
    double a = *(const double *)left;
    double b = *(const double *)right;
    if (a < b) {
        return -1;
    }
    if (a > b) {
        return 1;
    }
    return 0;
}

void singularity_numbers_sort(uint64_t handle) {
    numbers *list = from_handle(handle);
    if (list->length > 1) {
        qsort(list->data, list->length, sizeof(double), compare_numbers);
    }
}
