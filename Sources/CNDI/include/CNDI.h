// Minimal subset of the NDI SDK (Processing.NDI.Lib.h) needed to send video with alpha.
// Layouts follow the NDI 5/6 SDK headers. libndi.dylib is loaded at runtime with dlopen,
// so the full SDK isn't needed to build; see NDISender.swift for the search path.
//
// NDI® is a registered trademark of Vizrt NDI AB. https://ndi.video
#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef void *NDIlib_send_instance_t;

typedef struct NDIlib_send_create_t {
    const char *p_ndi_name;
    const char *p_groups;
    bool clock_video;
    bool clock_audio;
} NDIlib_send_create_t;

// FourCC 'BGRA': 8-bit B,G,R,A per pixel, straight (non-premultiplied) alpha.
#define CNDI_FOURCC_BGRA ((int)('B' | ('G' << 8) | ('R' << 16) | ('A' << 24)))
#define CNDI_FRAME_FORMAT_PROGRESSIVE 1
#define CNDI_SEND_TIMECODE_SYNTHESIZE INT64_MAX

typedef struct NDIlib_video_frame_v2_t {
    int xres, yres;
    int FourCC;
    int frame_rate_N, frame_rate_D;
    float picture_aspect_ratio;
    int frame_format_type;
    int64_t timecode;
    uint8_t *p_data;
    int line_stride_in_bytes;   // union with data_size_in_bytes in the SDK
    const char *p_metadata;
    int64_t timestamp;
} NDIlib_video_frame_v2_t;

typedef bool (*CNDI_initialize_fn)(void);
typedef void (*CNDI_destroy_fn)(void);
typedef const char *(*CNDI_version_fn)(void);
typedef NDIlib_send_instance_t (*CNDI_send_create_fn)(const NDIlib_send_create_t *);
typedef void (*CNDI_send_destroy_fn)(NDIlib_send_instance_t);
typedef void (*CNDI_send_send_video_v2_fn)(NDIlib_send_instance_t, const NDIlib_video_frame_v2_t *);
typedef int (*CNDI_send_get_no_connections_fn)(NDIlib_send_instance_t, uint32_t timeout_ms);

// --- Receiving (used by notation-tool's ndi-grab to check the output end to end) ---
typedef void *NDIlib_find_instance_t;
typedef void *NDIlib_recv_instance_t;

typedef struct NDIlib_find_create_t {
    bool show_local_sources;
    const char *p_groups;
    const char *p_extra_ips;
} NDIlib_find_create_t;

typedef struct NDIlib_source_t {
    const char *p_ndi_name;
    const char *p_url_address;  // union with p_ip_address in the SDK
} NDIlib_source_t;

typedef struct NDIlib_recv_create_v3_t {
    NDIlib_source_t source_to_connect_to;
    int color_format;      // 0 = BGRX_BGRA
    int bandwidth;         // 100 = highest
    bool allow_video_fields;
    const char *p_ndi_recv_name;
} NDIlib_recv_create_v3_t;

typedef NDIlib_find_instance_t (*CNDI_find_create_v2_fn)(const NDIlib_find_create_t *);
typedef void (*CNDI_find_destroy_fn)(NDIlib_find_instance_t);
typedef bool (*CNDI_find_wait_for_sources_fn)(NDIlib_find_instance_t, uint32_t timeout_ms);
typedef const NDIlib_source_t *(*CNDI_find_get_current_sources_fn)(NDIlib_find_instance_t, uint32_t *count);
typedef NDIlib_recv_instance_t (*CNDI_recv_create_v3_fn)(const NDIlib_recv_create_v3_t *);
typedef void (*CNDI_recv_destroy_fn)(NDIlib_recv_instance_t);
typedef int (*CNDI_recv_capture_v2_fn)(NDIlib_recv_instance_t, NDIlib_video_frame_v2_t *, void *audio, void *metadata, uint32_t timeout_ms);
typedef void (*CNDI_recv_free_video_v2_fn)(NDIlib_recv_instance_t, const NDIlib_video_frame_v2_t *);
