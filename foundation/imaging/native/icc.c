#include <ctype.h>
#include <lcms2.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    cmsHPROFILE profile;
    char description[256];
    uint8_t *saved;
    uint32_t saved_size;
} icc_profile;

typedef struct {
    uint8_t *data;
    uint64_t size;
} icc_blob;

static uint64_t wrap_profile(cmsHPROFILE handle) {
    if (handle == NULL) {
        return 0;
    }
    icc_profile *p = calloc(1, sizeof(icc_profile));
    if (p == NULL) {
        cmsCloseProfile(handle);
        return 0;
    }
    p->profile = handle;
    char buffer[256] = {0};
    cmsUInt32Number n = cmsGetProfileInfoASCII(
        handle, cmsInfoDescription, "en", "US", buffer, sizeof(buffer));
    if (n > 0) {
        buffer[sizeof(buffer) - 1] = '\0';
        char *start = buffer;
        while (*start != '\0' && isspace((unsigned char)*start)) {
            start++;
        }
        size_t len = strlen(start);
        while (len > 0 && isspace((unsigned char)start[len - 1])) {
            start[--len] = '\0';
        }
        memcpy(p->description, start, len + 1);
    }
    return (uint64_t)(uintptr_t)p;
}

static icc_profile *profile_of(uint64_t handle) {
    return (icc_profile *)(uintptr_t)handle;
}

uint64_t singularity_icc_srgb(void) {
    return wrap_profile(cmsCreate_sRGBProfile());
}

uint64_t singularity_icc_lab(void) {
    return wrap_profile(cmsCreateLab4Profile(NULL));
}

uint64_t singularity_icc_rgb(
    const double *primaries,
    double gamma,
    int32_t srgb_curve
) {
    cmsCIExyY white = {primaries[6], primaries[7], 1.0};
    cmsCIExyYTRIPLE prim = {
        {primaries[0], primaries[1], 1.0},
        {primaries[2], primaries[3], 1.0},
        {primaries[4], primaries[5], 1.0},
    };
    cmsToneCurve *curve;
    if (srgb_curve) {
        double parameters[5] = {
            2.4, 1.0 / 1.055, 0.055 / 1.055, 1.0 / 12.92, 0.04045};
        curve = cmsBuildParametricToneCurve(NULL, 4, parameters);
    } else {
        curve = cmsBuildGamma(NULL, gamma);
    }
    cmsToneCurve *curves[3] = {curve, curve, curve};
    cmsHPROFILE h = cmsCreateRGBProfile(&white, &prim, curves);
    cmsFreeToneCurve(curve);
    return wrap_profile(h);
}

uint64_t singularity_icc_from_memory(const uint8_t *data, uint64_t size) {
    if (size > UINT32_MAX) {
        return 0;
    }
    return wrap_profile(cmsOpenProfileFromMem(data, (cmsUInt32Number)size));
}

void singularity_icc_close(uint64_t handle) {
    icc_profile *p = profile_of(handle);
    if (p == NULL) {
        return;
    }
    cmsCloseProfile(p->profile);
    free(p->saved);
    free(p);
}

const uint8_t *singularity_icc_description(uint64_t handle) {
    return (const uint8_t *)profile_of(handle)->description;
}

uint64_t singularity_icc_description_length(uint64_t handle) {
    return strlen(profile_of(handle)->description);
}

uint64_t singularity_icc_save(uint64_t handle) {
    icc_profile *p = profile_of(handle);
    free(p->saved);
    p->saved = NULL;
    p->saved_size = 0;
    cmsUInt32Number size = 0;
    if (!cmsSaveProfileToMem(p->profile, NULL, &size) || size == 0) {
        return 0;
    }
    p->saved = malloc(size);
    if (p->saved == NULL) {
        return 0;
    }
    if (!cmsSaveProfileToMem(p->profile, p->saved, &size)) {
        free(p->saved);
        p->saved = NULL;
        return 0;
    }
    p->saved_size = size;
    return size;
}

const uint8_t *singularity_icc_saved(uint64_t handle) {
    return profile_of(handle)->saved;
}

int32_t singularity_icc_is_rgb(uint64_t handle) {
    return cmsGetColorSpace(profile_of(handle)->profile) == cmsSigRgbData;
}

uint64_t singularity_icc_transform(
    uint64_t source,
    uint64_t target,
    int32_t intent,
    int32_t black_point
) {
    cmsUInt32Number flags = cmsFLAGS_NOCACHE | cmsFLAGS_COPY_ALPHA;
    if (black_point) {
        flags |= cmsFLAGS_BLACKPOINTCOMPENSATION;
    }
    cmsHTRANSFORM t = cmsCreateTransform(
        profile_of(source)->profile, TYPE_RGBA_FLT,
        profile_of(target)->profile, TYPE_RGBA_FLT,
        (cmsUInt32Number)intent, flags);
    return (uint64_t)(uintptr_t)t;
}

uint64_t singularity_icc_proofing_transform(
    uint64_t source,
    uint64_t target,
    uint64_t proof,
    int32_t intent,
    int32_t gamut_warning
) {
    cmsUInt32Number flags = cmsFLAGS_NOCACHE | cmsFLAGS_COPY_ALPHA |
        cmsFLAGS_SOFTPROOFING | cmsFLAGS_BLACKPOINTCOMPENSATION;
    if (gamut_warning) {
        flags |= cmsFLAGS_GAMUTCHECK;
        cmsUInt16Number alarm[cmsMAXCHANNELS] = {0};
        alarm[0] = 0x0000;
        alarm[1] = 0xFFFF;
        alarm[2] = 0xFFFF;
        cmsSetAlarmCodes(alarm);
    }
    cmsHTRANSFORM t = cmsCreateProofingTransform(
        profile_of(source)->profile, TYPE_RGBA_FLT,
        profile_of(target)->profile, TYPE_RGBA_FLT,
        profile_of(proof)->profile,
        (cmsUInt32Number)intent, INTENT_RELATIVE_COLORIMETRIC, flags);
    return (uint64_t)(uintptr_t)t;
}

void singularity_icc_transform_free(uint64_t handle) {
    if (handle != 0) {
        cmsDeleteTransform((cmsHTRANSFORM)(uintptr_t)handle);
    }
}

void singularity_icc_transform_apply(
    uint64_t handle,
    float *pixels,
    uint64_t count
) {
    if (handle == 0 || pixels == NULL || count > UINT32_MAX) {
        return;
    }
    cmsDoTransform(
        (cmsHTRANSFORM)(uintptr_t)handle, pixels, pixels,
        (cmsUInt32Number)count);
}

uint64_t singularity_icc_blob_read(const uint8_t *path) {
    FILE *file = fopen((const char *)path, "rb");
    if (file == NULL) {
        return 0;
    }
    icc_blob *blob = calloc(1, sizeof(icc_blob));
    size_t capacity = 65536;
    if (blob != NULL) {
        blob->data = malloc(capacity);
    }
    if (blob == NULL || blob->data == NULL) {
        free(blob);
        fclose(file);
        return 0;
    }
    int failed = 0;
    size_t got;
    while ((got = fread(blob->data + blob->size, 1,
                        capacity - blob->size, file)) > 0) {
        blob->size += got;
        if (blob->size == capacity) {
            capacity *= 2;
            uint8_t *grown = realloc(blob->data, capacity);
            if (grown == NULL) {
                failed = 1;
                break;
            }
            blob->data = grown;
        }
    }
    failed = failed || ferror(file);
    fclose(file);
    if (failed) {
        free(blob->data);
        free(blob);
        return 0;
    }
    return (uint64_t)(uintptr_t)blob;
}

const uint8_t *singularity_icc_blob_data(uint64_t handle) {
    return ((icc_blob *)(uintptr_t)handle)->data;
}

uint64_t singularity_icc_blob_size(uint64_t handle) {
    return ((icc_blob *)(uintptr_t)handle)->size;
}

void singularity_icc_blob_free(uint64_t handle) {
    icc_blob *blob = (icc_blob *)(uintptr_t)handle;
    if (blob != NULL) {
        free(blob->data);
        free(blob);
    }
}

uint8_t *singularity_icc_scratch(uint64_t size) {
    return malloc(size == 0 ? 1 : size);
}

void singularity_icc_scratch_free(uint8_t *data) {
    free(data);
}
