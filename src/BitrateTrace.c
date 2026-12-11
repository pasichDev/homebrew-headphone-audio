#include "BitrateTrace.h"
#include <math.h>

void HAAppendBitrate(HABitrateTrace *trace, double time, double kbps) {
    if (!isfinite(kbps) || kbps < 0 || !isfinite(time)) return;
    if (trace->count) {
        size_t last = (trace->next + HABitrateCapacity - 1) % HABitrateCapacity;
        if (time - trace->points[last].time < 1) return;
    }
    trace->points[trace->next] = (HABitratePoint){time, kbps};
    trace->next = (trace->next + 1) % HABitrateCapacity;
    if (trace->count < HABitrateCapacity) trace->count++;
}

void HADrawBitrate(CGContextRef ctx, CGRect rect, const HABitrateTrace *trace, double now,
                   CGColorRef line, CGColorRef fill, CGColorRef grid) {
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, rect);
    CGFloat x0 = CGRectGetMinX(rect), y0 = CGRectGetMinY(rect) + 2;
    CGFloat width = rect.size.width, height = rect.size.height - 4;
    CGContextSetStrokeColorWithColor(ctx, grid);
    CGContextSetLineWidth(ctx, 0.65);
    for (int i = 0; i <= 3; i++) {
        CGFloat y = y0 + height * i / 3;
        CGContextMoveToPoint(ctx, x0, y);
        CGContextAddLineToPoint(ctx, x0 + width, y);
    }
    CGContextStrokePath(ctx);
    double start = now - HABitrateWindow;
    size_t first = (trace->next + HABitrateCapacity - trace->count) % HABitrateCapacity;
    double ceiling = 1000;
    for (size_t i = 0; i < trace->count; i++) {
        HABitratePoint p = trace->points[(first + i) % HABitrateCapacity];
        if (p.time >= start) ceiling = fmax(ceiling, ceil(p.kbps / 250) * 250);
    }
    CGContextSetLineWidth(ctx, 2);
    CGContextSetStrokeColorWithColor(ctx, line);
    CGContextSetFillColorWithColor(ctx, fill);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGPoint prev = CGPointZero;
    double prevTime = -INFINITY;
    for (size_t i = 0; i < trace->count; i++) {
        HABitratePoint p = trace->points[(first + i) % HABitrateCapacity];
        if (p.time < start || p.time > now) continue;
        CGPoint pt = CGPointMake(x0 + width * (p.time - start) / HABitrateWindow, y0 + height * p.kbps / ceiling);
        if (p.time - prevTime < 2.5) {
            CGPoint area[] = {{prev.x, y0}, prev, pt, {pt.x, y0}};
            CGContextAddLines(ctx, area, 4);
            CGContextClosePath(ctx);
            CGContextFillPath(ctx);
            CGContextMoveToPoint(ctx, prev.x, prev.y);
            CGContextAddLineToPoint(ctx, pt.x, pt.y);
            CGContextStrokePath(ctx);
        }
        prev = pt;
        prevTime = p.time;
    }
    if (isfinite(prevTime)) {
        CGContextSetFillColorWithColor(ctx, line);
        CGContextFillEllipseInRect(ctx, CGRectMake(prev.x-2, prev.y-2, 4, 4));
    }
    CGContextRestoreGState(ctx);
}
