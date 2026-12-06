// Generates KittenReader's Retina macOS DMG installer background (@1x + @2x -> multi-rep TIFF).
// Matches KittenReader's exact theme palettes from ui/tokens.css (default: smokyFire dark).
// Build & run:
//   clang -O2 -fobjc-arc -Wall -Wextra -Werror -framework Cocoa scripts/make_dmg_bg.m -o /tmp/make_dmg_bg
//   /tmp/make_dmg_bg --out <path.tiff> [--version 0.0.11] [--theme smokyFire|pineEmber|obsidianPlum] [--preview-png <path.png>]

#import <Cocoa/Cocoa.h>

typedef struct {
    CGFloat bgTop[3];
    CGFloat bgBot[3];
    CGFloat cardTop[3];
    CGFloat cardBot[3];
    CGFloat dropFill[3];
    CGFloat accent[3];
    CGFloat textPrimary[3];
    CGFloat textSecondary[3];
    CGFloat textMuted[3];
    CGFloat faceCutout[3];
} DmgPalette;

static NSColor *srgbColor(const CGFloat c[3], CGFloat alpha) {
    return [NSColor colorWithSRGBRed:c[0] / 255.0 green:c[1] / 255.0 blue:c[2] / 255.0 alpha:alpha];
}

static DmgPalette paletteForTheme(NSString *theme) {
    if ([theme isEqualToString:@"pineEmber"]) {
        return (DmgPalette){
            .bgTop         = {25, 53, 53},
            .bgBot         = {16, 36, 36},
            .cardTop       = {35, 72, 72},
            .cardBot       = {24, 51, 51},
            .dropFill      = {18, 40, 40},
            .accent        = {249, 201, 130},
            .textPrimary   = {247, 242, 232},
            .textSecondary = {194, 216, 216},
            .textMuted     = {160, 190, 190},
            .faceCutout    = {25, 52, 52},
        };
    }
    if ([theme isEqualToString:@"obsidianPlum"]) {
        return (DmgPalette){
            .bgTop         = {50, 29, 42},
            .bgBot         = {32, 18, 27},
            .cardTop       = {68, 40, 57},
            .cardBot       = {49, 29, 41},
            .dropFill      = {38, 22, 32},
            .accent        = {244, 163, 132},
            .textPrimary   = {250, 239, 233},
            .textSecondary = {222, 198, 211},
            .textMuted     = {194, 168, 182},
            .faceCutout    = {48, 28, 40},
        };
    }
    // smokyFire dark (KittenReader default)
    return (DmgPalette){
        .bgTop         = {24, 18, 13},      // warm obsidian highlight (#18120D)
        .bgBot         = {14, 10, 7},       // deep smoky fire base (#0E0A07)
        .cardTop       = {34, 26, 19},      // warm studio surface (#221A13)
        .cardBot       = {24, 18, 13},      // #18120D
        .dropFill      = {20, 15, 11},      // recessed drop well (#140F0B)
        .accent        = {255, 148, 8},     // --accent #FF9408
        .textPrimary   = {243, 244, 245},   // --text #F3F4F5
        .textSecondary = {182, 175, 168},   // --text-2 #B6AFA8
        .textMuted     = {147, 139, 132},   // --text-3 #938B84
        .faceCutout    = {24, 18, 13},
    };
}

static void drawKittenLogo(CGContextRef cg, CGRect rect, NSColor *fillColor, NSColor *faceColor) {
    // Exact geometry from assets/kitten-logo.svg & scripts/make_icon.py (viewBox 0..24)
    CGFloat sx = rect.size.width / 24.0;
    CGFloat sy = rect.size.height / 24.0;
    CGFloat ox = rect.origin.x;
    CGFloat oy = rect.origin.y;

    CGContextSaveGState(cg);

    CGMutablePathRef head = CGPathCreateMutable();
    CGPathMoveToPoint(head, NULL, ox + 4.0 * sx, oy + 13.4 * sy);
    CGPathAddLineToPoint(head, NULL, ox + 4.7 * sx, oy + 5.1 * sy);
    CGPathAddQuadCurveToPoint(head, NULL, ox + 4.9 * sx, oy + 3.8 * sy, ox + 6.2 * sx, oy + 4.4 * sy);
    CGPathAddLineToPoint(head, NULL, ox + 9.3 * sx, oy + 6.7 * sy);
    CGPathAddQuadCurveToPoint(head, NULL, ox + 12.0 * sx, oy + 6.1 * sy, ox + 14.7 * sx, oy + 6.7 * sy);
    CGPathAddLineToPoint(head, NULL, ox + 17.8 * sx, oy + 4.4 * sy);
    CGPathAddQuadCurveToPoint(head, NULL, ox + 19.1 * sx, oy + 3.8 * sy, ox + 19.3 * sx, oy + 5.1 * sy);
    CGPathAddLineToPoint(head, NULL, ox + 20.0 * sx, oy + 13.4 * sy);
    CGPathAddCurveToPoint(head, NULL,
                          ox + 20.0 * sx, oy + 17.8 * sy,
                          ox + 16.7 * sx, oy + 20.3 * sy,
                          ox + 12.0 * sx, oy + 20.3 * sy);
    CGPathAddCurveToPoint(head, NULL,
                          ox + 7.3 * sx, oy + 20.3 * sy,
                          ox + 4.0 * sx, oy + 17.8 * sy,
                          ox + 4.0 * sx, oy + 13.4 * sy);
    CGPathCloseSubpath(head);

    CGContextAddPath(cg, head);
    CGContextSetFillColorWithColor(cg, fillColor.CGColor);
    CGContextFillPath(cg);
    CGPathRelease(head);

    // Eyes
    CGContextSetFillColorWithColor(cg, faceColor.CGColor);
    CGFloat eyeXs[2] = {9.1, 14.9};
    for (int i = 0; i < 2; i++) {
        CGRect er = CGRectMake(ox + (eyeXs[i] - 1.15) * sx, oy + (12.5 - 1.30) * sy, 2.30 * sx, 2.60 * sy);
        CGContextFillEllipseInRect(cg, er);
    }

    // Nose
    CGMutablePathRef nose = CGPathCreateMutable();
    CGPathMoveToPoint(nose, NULL, ox + 10.95 * sx, oy + 14.45 * sy);
    CGPathAddQuadCurveToPoint(nose, NULL, ox + 12.0 * sx, oy + 14.05 * sy, ox + 13.05 * sx, oy + 14.45 * sy);
    CGPathAddQuadCurveToPoint(nose, NULL, ox + 12.45 * sx, oy + 15.60 * sy, ox + 12.0 * sx, oy + 15.70 * sy);
    CGPathAddQuadCurveToPoint(nose, NULL, ox + 11.55 * sx, oy + 15.60 * sy, ox + 10.95 * sx, oy + 14.45 * sy);
    CGPathCloseSubpath(nose);
    CGContextAddPath(cg, nose);
    CGContextFillPath(cg);
    CGPathRelease(nose);

    // Mouth
    CGMutablePathRef mouth = CGPathCreateMutable();
    CGPathMoveToPoint(mouth, NULL, ox + 10.45 * sx, oy + 16.65 * sy);
    CGPathAddQuadCurveToPoint(mouth, NULL, ox + 11.2 * sx, oy + 17.45 * sy, ox + 12.0 * sx, oy + 16.55 * sy);
    CGPathAddQuadCurveToPoint(mouth, NULL, ox + 12.8 * sx, oy + 17.45 * sy, ox + 13.55 * sx, oy + 16.65 * sy);
    CGContextAddPath(cg, mouth);
    CGContextSetStrokeColorWithColor(cg, faceColor.CGColor);
    CGContextSetLineWidth(cg, MAX(1.0, 0.95 * sx));
    CGContextSetLineCap(cg, kCGLineCapRound);
    CGContextSetLineJoin(cg, kCGLineJoinRound);
    CGContextStrokePath(cg);
    CGPathRelease(mouth);

    CGContextRestoreGState(cg);
}

static NSData *renderCanvas(CGFloat width, CGFloat height, CGFloat scale, NSString *version, DmgPalette pal) {
    NSInteger pw = (NSInteger)(width * scale);
    NSInteger ph = (NSInteger)(height * scale);
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:pw
                      pixelsHigh:ph
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:0
                    bitsPerPixel:0];
    if (!rep) return nil;
    rep.size = NSMakeSize(width, height);

    NSGraphicsContext *bmpCtx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    if (!bmpCtx) return nil;
    CGContextRef cg = bmpCtx.CGContext;
    CGContextSaveGState(cg);

    // rep.size = (width, height) already scales the bitmap context by `scale`;
    // only flip Y into top-left logical coordinates matching Finder icon coordinates 1:1.
    CGContextTranslateCTM(cg, 0, height);
    CGContextScaleCTM(cg, 1.0, -1.0);

    NSGraphicsContext *flipped = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:flipped];

    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    NSColor *bgTop = srgbColor(pal.bgTop, 1.0);
    NSColor *bgBot = srgbColor(pal.bgBot, 1.0);
    NSColor *cardTop = srgbColor(pal.cardTop, 1.0);
    NSColor *cardBot = srgbColor(pal.cardBot, 1.0);
    NSColor *dropFill = srgbColor(pal.dropFill, 0.90);
    NSColor *accent = srgbColor(pal.accent, 1.0);
    NSColor *textPrimary = srgbColor(pal.textPrimary, 1.0);
    NSColor *textSecondary = srgbColor(pal.textSecondary, 1.0);
    NSColor *textMuted = srgbColor(pal.textMuted, 0.84);
    NSColor *faceCutout = srgbColor(pal.faceCutout, 1.0);

    // 1. Deep obsidian gradient backdrop
    CGFloat locs[2] = {0.0, 1.0};
    NSArray *bgCols = @[(__bridge id)bgTop.CGColor, (__bridge id)bgBot.CGColor];
    CGGradientRef bgGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bgCols, locs);
    CGContextDrawLinearGradient(cg, bgGrad, CGPointMake(width * 0.5, 0), CGPointMake(width * 0.5, height), 0);
    CGGradientRelease(bgGrad);

    // 2. Subtle ambient ember radial glows (top brand warmth + left app origin warmth)
    NSArray *topCols = @[
        (__bridge id)[accent colorWithAlphaComponent:0.085].CGColor,
        (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor
    ];
    CGGradientRef topGlow = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)topCols, locs);
    CGContextDrawRadialGradient(cg, topGlow, CGPointMake(width * 0.5, 36), 0, CGPointMake(width * 0.5, 36), 270, 0);
    CGGradientRelease(topGlow);

    CGPoint leftIconCenter = CGPointMake(178.0, 217.0);
    CGPoint rightIconCenter = CGPointMake(462.0, 217.0);

    NSArray *appCols = @[
        (__bridge id)[accent colorWithAlphaComponent:0.12].CGColor,
        (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor
    ];
    CGGradientRef appGlow = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)appCols, locs);
    CGContextDrawRadialGradient(cg, appGlow, leftIconCenter, 10, leftIconCenter, 175, 0);
    CGGradientRelease(appGlow);

    // 3. Header: Kitten brand mark + "KittenReader" + subtle version pill
    CGFloat badgeSize = 34.0;
    NSDictionary *titleAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:23.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: textPrimary,
        NSKernAttributeName: @(-0.45),
    };
    NSAttributedString *titleStr = [[NSAttributedString alloc] initWithString:@"KittenReader" attributes:titleAttrs];
    NSSize titleSize = titleStr.size;

    NSDictionary *pillAttrs = @{
        NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: textSecondary,
    };
    NSAttributedString *pillStr = [[NSAttributedString alloc]
        initWithString:[NSString stringWithFormat:@"v%@", version] attributes:pillAttrs];
    NSSize pillTextSize = pillStr.size;
    CGFloat pillW = ceil(pillTextSize.width) + 18.0;
    CGFloat pillH = 22.0;

    CGFloat gap1 = 11.0, gap2 = 10.0;
    CGFloat headerTotalW = badgeSize + gap1 + titleSize.width + gap2 + pillW;
    CGFloat headerStartX = round((width - headerTotalW) / 2.0);
    CGFloat headerCenterY = 48.0;

    // Brand mark tile
    CGRect badgeRect = CGRectMake(headerStartX, round(headerCenterY - badgeSize / 2.0), badgeSize, badgeSize);
    CGPathRef badgePath = CGPathCreateWithRoundedRect(badgeRect, 9.0, 9.0, NULL);
    CGContextAddPath(cg, badgePath);
    CGContextSetFillColorWithColor(cg, [accent colorWithAlphaComponent:0.14].CGColor);
    CGContextFillPath(cg);
    CGContextAddPath(cg, badgePath);
    CGContextSetStrokeColorWithColor(cg, [accent colorWithAlphaComponent:0.36].CGColor);
    CGContextSetLineWidth(cg, 1.0);
    CGContextStrokePath(cg);
    CGPathRelease(badgePath);
    drawKittenLogo(cg, CGRectInset(badgeRect, 4.5, 4.5), accent, faceCutout);

    // Brand title (Smoky Fire Accent Orange #FF9408)
    CGFloat titleX = headerStartX + badgeSize + gap1;
    [titleStr drawAtPoint:NSMakePoint(titleX, round(headerCenterY - titleSize.height / 2.0) - 0.5)];

    // Quiet version pill (keeps accent focus on brand name + arrow)
    CGFloat pillX = round(titleX + titleSize.width + gap2);
    CGRect pillRect = CGRectMake(pillX, round(headerCenterY - pillH / 2.0) + 0.5, pillW, pillH);
    CGPathRef pillPath = CGPathCreateWithRoundedRect(pillRect, pillH / 2.0, pillH / 2.0, NULL);
    CGContextAddPath(cg, pillPath);
    CGContextSetFillColorWithColor(cg, [cardTop colorWithAlphaComponent:0.95].CGColor);
    CGContextFillPath(cg);
    CGContextAddPath(cg, pillPath);
    CGContextSetStrokeColorWithColor(cg, [textPrimary colorWithAlphaComponent:0.14].CGColor);
    CGContextSetLineWidth(cg, 1.0);
    CGContextStrokePath(cg);
    CGPathRelease(pillPath);
    [pillStr drawAtPoint:NSMakePoint(
        pillRect.origin.x + (pillW - pillTextSize.width) / 2.0,
        pillRect.origin.y + (pillH - pillTextSize.height) / 2.0 - 0.5
    )];

    // Subtitle
    NSDictionary *subAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:13.5 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: textSecondary,
    };
    NSAttributedString *subStr = [[NSAttributedString alloc]
        initWithString:@"Zum Installieren in „Programme“ ziehen" attributes:subAttrs];
    NSSize subSize = subStr.size;
    [subStr drawAtPoint:NSMakePoint(round((width - subSize.width) / 2.0), 80.0)];

    // 4. Symmetric Dashed Pods (176x174 at y=144..318, center y=231)
    // Finder renders 96x96 icon at y=169..265 and BLACK (#000) 13pt label text at ~y=272..287
    // on custom DMG backgrounds. Placing a crisp Accent-Orange (#FF9408) pill at y=267..293
    // gives 9.5:1 WCAG AAA contrast (matching KittenReader's --accent / --on-accent buttons)
    // with exact 25pt top (169-144) and 25pt bottom (318-293) margins inside each dashed box.
    CGFloat podW = 176.0, podH = 174.0, podTop = 144.0, podRadius = 22.0;
    CGFloat dash[2] = {6.0, 5.0};

    // Left Pod: KittenReader.app origin (warm dark surface + matching accent-orange dashed frame)
    CGRect leftPod = CGRectMake(round(leftIconCenter.x - podW / 2.0), podTop, podW, podH);
    CGPathRef leftPath = CGPathCreateWithRoundedRect(leftPod, podRadius, podRadius, NULL);
    CGContextSaveGState(cg);
    CGContextAddPath(cg, leftPath);
    CGContextClip(cg);
    NSArray *cardCols = @[(__bridge id)cardTop.CGColor, (__bridge id)cardBot.CGColor];
    CGGradientRef cardGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)cardCols, locs);
    CGContextDrawLinearGradient(cg, cardGrad,
                                CGPointMake(CGRectGetMidX(leftPod), CGRectGetMinY(leftPod)),
                                CGPointMake(CGRectGetMidX(leftPod), CGRectGetMaxY(leftPod)), 0);
    CGGradientRelease(cardGrad);
    CGContextRestoreGState(cg);

    CGContextSaveGState(cg);
    CGContextAddPath(cg, leftPath);
    CGContextSetStrokeColorWithColor(cg, [accent colorWithAlphaComponent:0.36].CGColor);
    CGContextSetLineWidth(cg, 1.3);
    CGContextSetLineDash(cg, 0, dash, 2);
    CGContextStrokePath(cg);
    CGContextRestoreGState(cg);
    CGPathRelease(leftPath);

    // Right Pod: Applications drop target well (recessed dark well + matching accent-orange dashed frame)
    CGRect rightPod = CGRectMake(round(rightIconCenter.x - podW / 2.0), podTop, podW, podH);
    CGPathRef rightPath = CGPathCreateWithRoundedRect(rightPod, podRadius, podRadius, NULL);
    CGContextAddPath(cg, rightPath);
    CGContextSetFillColorWithColor(cg, dropFill.CGColor);
    CGContextFillPath(cg);

    CGContextSaveGState(cg);
    CGContextAddPath(cg, rightPath);
    CGContextSetStrokeColorWithColor(cg, [accent colorWithAlphaComponent:0.36].CGColor);
    CGContextSetLineWidth(cg, 1.3);
    CGContextSetLineDash(cg, 0, dash, 2);
    CGContextStrokePath(cg);
    CGContextRestoreGState(cg);
    CGPathRelease(rightPath);

    // High-contrast Accent-Orange label pills behind Finder's black item names ("KittenReader" / "Applications")
    // Measured directly from live Finder rendering: y=270..294 (24pt capsule, mid=282) centers both
    // cap-to-baseline ("KittenReader") and descenders ("Applications") with clean clearance below the alias badge.
    CGFloat lblPillW = 128.0, lblPillH = 24.0, lblPillY = 270.0, lblPillR = 12.0;
    CGFloat labelXs[2] = {leftIconCenter.x, rightIconCenter.x};
    for (int i = 0; i < 2; i++) {
        CGRect lpRect = CGRectMake(round(labelXs[i] - lblPillW / 2.0), lblPillY, lblPillW, lblPillH);
        CGPathRef lpPath = CGPathCreateWithRoundedRect(lpRect, lblPillR, lblPillR, NULL);
        CGContextAddPath(cg, lpPath);
        CGContextSetFillColorWithColor(cg, accent.CGColor);
        CGContextFillPath(cg);
        CGPathRelease(lpPath);
    }

    // 5. Center directional arrow (Left -> Right, aligned optically with the icons & boxes)
    CGFloat arrowY = 222.0;
    CGFloat arrowStartX = 294.0, arrowEndX = 350.0;

    // Subtle trailing dots
    CGFloat dotX[2] = {281.0, 288.0};
    CGFloat dotR[2] = {2.0, 2.3};
    CGFloat dotA[2] = {0.26, 0.48};
    for (int i = 0; i < 2; i++) {
        CGContextSetFillColorWithColor(cg, [accent colorWithAlphaComponent:dotA[i]].CGColor);
        CGContextFillEllipseInRect(cg, CGRectMake(dotX[i] - dotR[i], arrowY - dotR[i], dotR[i] * 2.0, dotR[i] * 2.0));
    }

    // Soft ambient glow behind arrow
    NSArray *arrGlowCols = @[
        (__bridge id)[accent colorWithAlphaComponent:0.10].CGColor,
        (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor
    ];
    CGGradientRef arrGlow = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)arrGlowCols, locs);
    CGContextDrawRadialGradient(cg, arrGlow, CGPointMake(326.0, arrowY), 2, CGPointMake(326.0, arrowY), 44, 0);
    CGGradientRelease(arrGlow);

    // Gradient shaft
    CGContextSaveGState(cg);
    CGRect shaftRect = CGRectMake(arrowStartX, arrowY - 1.35, arrowEndX - arrowStartX - 2.0, 2.7);
    CGPathRef shaftPath = CGPathCreateWithRoundedRect(shaftRect, 1.35, 1.35, NULL);
    CGContextAddPath(cg, shaftPath);
    CGContextClip(cg);
    NSArray *shaftCols = @[
        (__bridge id)[accent colorWithAlphaComponent:0.32].CGColor,
        (__bridge id)accent.CGColor
    ];
    CGGradientRef shaftGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)shaftCols, locs);
    CGContextDrawLinearGradient(cg, shaftGrad, CGPointMake(arrowStartX, arrowY), CGPointMake(arrowEndX, arrowY), 0);
    CGGradientRelease(shaftGrad);
    CGPathRelease(shaftPath);
    CGContextRestoreGState(cg);

    // Crisp chevron arrow tip
    CGMutablePathRef chev = CGPathCreateMutable();
    CGPathMoveToPoint(chev, NULL, arrowEndX - 10.0, arrowY - 9.5);
    CGPathAddLineToPoint(chev, NULL, arrowEndX, arrowY);
    CGPathAddLineToPoint(chev, NULL, arrowEndX - 10.0, arrowY + 9.5);
    CGContextAddPath(cg, chev);
    CGContextSetStrokeColorWithColor(cg, accent.CGColor);
    CGContextSetLineWidth(cg, 2.7);
    CGContextSetLineCap(cg, kCGLineCapRound);
    CGContextSetLineJoin(cg, kCGLineJoinRound);
    CGContextStrokePath(cg);
    CGPathRelease(chev);

    // 6. Quiet bottom metadata strip (comfortably inside the 640x400 safe zone; y=400..460 continues dark obsidian seamlessly)
    NSDictionary *footAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: textMuted,
        NSKernAttributeName: @(0.25),
    };
    NSAttributedString *footStr = [[NSAttributedString alloc]
        initWithString:@"Lokal auf dem Mac   ·   Apple Silicon   ·   Ohne Cloud" attributes:footAttrs];
    NSSize footSize = footStr.size;
    [footStr drawAtPoint:NSMakePoint(round((width - footSize.width) / 2.0), 352.0)];

    CGColorSpaceRelease(cs);
    [NSGraphicsContext restoreGraphicsState];
    CGContextRestoreGState(cg);

    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *outTiff = @"";
        NSString *previewPng = @"";
        NSString *version = @"0.0.11";
        NSString *theme = @"smokyFire";

        for (int i = 1; i < argc; i++) {
            NSString *arg = [NSString stringWithUTF8String:argv[i]];
            if ([arg isEqualToString:@"--out"] && i + 1 < argc) {
                outTiff = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--preview-png"] && i + 1 < argc) {
                previewPng = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--version"] && i + 1 < argc) {
                version = [NSString stringWithUTF8String:argv[++i]];
            } else if ([arg isEqualToString:@"--theme"] && i + 1 < argc) {
                theme = [NSString stringWithUTF8String:argv[++i]];
            }
        }
        if (outTiff.length == 0) {
            fprintf(stderr, "Usage: make_dmg_bg --out <path.tiff> [--version 0.0.11] [--theme smokyFire|pineEmber|obsidianPlum] [--preview-png <path.png>]\n");
            return 2;
        }

        DmgPalette pal = paletteForTheme(theme);
        // Logical canvas is 640x460 (all artwork fits cleanly inside 640x400; 400..460 provides seamless
        // obsidian dark bleed so Finder never exposes white borders whether Tab/Path bars are on or off).
        CGFloat width = 640.0, height = 460.0;
        NSData *d1 = renderCanvas(width, height, 1.0, version, pal);
        NSData *d2 = renderCanvas(width, height, 2.0, version, pal);
        if (!d1 || !d2) {
            fprintf(stderr, "ERROR: Failed to render DMG background canvas.\n");
            return 1;
        }

        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"kitten_dmg_bg_%@", [[NSUUID UUID] UUIDString]]];
        [fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        // IMPORTANT: tiffutil -cathidpicheck requires the "@2x" filename suffix to tag the 2x layer as 144 DPI!
        NSString *p1 = [tmpDir stringByAppendingPathComponent:@"bg.png"];
        NSString *p2 = [tmpDir stringByAppendingPathComponent:@"bg@2x.png"];
        [d1 writeToFile:p1 atomically:YES];
        [d2 writeToFile:p2 atomically:YES];
        if (previewPng.length > 0) {
            [d2 writeToFile:previewPng atomically:YES];
        }

        NSString *outDir = [outTiff stringByDeletingLastPathComponent];
        if (outDir.length > 0) {
            [fm createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
        }

        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/tiffutil"];
        task.arguments = @[@"-cathidpicheck", p1, p2, @"-out", outTiff];
        NSError *err = nil;
        if (![task launchAndReturnError:&err]) {
            fprintf(stderr, "ERROR: Failed to launch tiffutil: %s\n", err.localizedDescription.UTF8String);
            [fm removeItemAtPath:tmpDir error:nil];
            return 1;
        }
        [task waitUntilExit];
        [fm removeItemAtPath:tmpDir error:nil];
        if (task.terminationStatus != 0) {
            fprintf(stderr, "ERROR: tiffutil exited with status %d\n", task.terminationStatus);
            return 1;
        }
        printf("Generated Retina DMG background (640x460 @72+144 DPI, theme=%s, v%s): %s\n",
               theme.UTF8String, version.UTF8String, outTiff.UTF8String);
        return 0;
    }
}
