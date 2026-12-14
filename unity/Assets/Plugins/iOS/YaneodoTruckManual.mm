#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>

extern "C" bool YaneodoRenderTruckManualPage(const char* pdfPath, int pageNumber, const char* outputPath) {
    if (pdfPath == NULL || outputPath == NULL || pageNumber < 1) {
        return false;
    }

    @autoreleasepool {
        NSString* pdfStr = [NSString stringWithUTF8String:pdfPath];
        NSString* outStr = [NSString stringWithUTF8String:outputPath];
        NSURL* pdfUrl = [NSURL fileURLWithPath:pdfStr];
        CGPDFDocumentRef document = CGPDFDocumentCreateWithURL((__bridge CFURLRef)pdfUrl);
        if (document == NULL) {
            return false;
        }

        size_t pageCount = CGPDFDocumentGetNumberOfPages(document);
        if ((size_t)pageNumber > pageCount) {
            CGPDFDocumentRelease(document);
            return false;
        }

        CGPDFPageRef page = CGPDFDocumentGetPage(document, (size_t)pageNumber);
        if (page == NULL) {
            CGPDFDocumentRelease(document);
            return false;
        }

        CGRect mediaBox = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
        int rotation = CGPDFPageGetRotationAngle(page);
        BOOL swapped = (rotation == 90 || rotation == 270 || rotation == -90 || rotation == -270);
        CGFloat pageWidth = swapped ? mediaBox.size.height : mediaBox.size.width;
        CGFloat pageHeight = swapped ? mediaBox.size.width : mediaBox.size.height;
        if (pageWidth <= 0 || pageHeight <= 0) {
            CGPDFDocumentRelease(document);
            return false;
        }

        CGFloat ratio = 1400.0 / MAX(pageWidth, pageHeight);
        CGSize targetSize = CGSizeMake(MAX(1.0, round(pageWidth * ratio)),
                                       MAX(1.0, round(pageHeight * ratio)));

        UIGraphicsImageRendererFormat* format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1.0;
        format.opaque = YES;
        UIGraphicsImageRenderer* renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:format];
        UIImage* image = [renderer imageWithActions:^(UIGraphicsImageRendererContext* rendererCtx) {
            CGContextRef ctx = rendererCtx.CGContext;
            CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
            CGContextFillRect(ctx, CGRectMake(0, 0, targetSize.width, targetSize.height));

            // Flip Y-axis for CoreGraphics PDF coordinate space and fit page into target rect.
            CGContextTranslateCTM(ctx, 0, targetSize.height);
            CGContextScaleCTM(ctx, 1.0, -1.0);
            CGAffineTransform pdfTransform = CGPDFPageGetDrawingTransform(
                page, kCGPDFMediaBox, CGRectMake(0, 0, targetSize.width, targetSize.height), 0, true);
            CGContextConcatCTM(ctx, pdfTransform);
            CGContextDrawPDFPage(ctx, page);
        }];

        CGPDFDocumentRelease(document);

        NSData* pngData = UIImagePNGRepresentation(image);
        if (pngData == nil) {
            return false;
        }
        return [pngData writeToFile:outStr atomically:YES] == YES;
    }
}
