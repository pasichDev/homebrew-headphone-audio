#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <stddef.h>

enum { HABitrateCapacity = 32, HABitrateWindow = 30 };
typedef struct { double time, kbps; } HABitratePoint;
typedef struct {
    HABitratePoint points[HABitrateCapacity];
    size_t next, count;
} HABitrateTrace;

void HAAppendBitrate(HABitrateTrace *trace, double time, double kbps);
void HADrawBitrate(CGContextRef ctx, CGRect rect, const HABitrateTrace *trace, double now,
                   CGColorRef line, CGColorRef fill, CGColorRef grid);
