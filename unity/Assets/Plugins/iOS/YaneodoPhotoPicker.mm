#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>

extern "C" void UnitySendMessage(const char* obj, const char* method, const char* msg);
extern UIViewController* UnityGetGLViewController(void);

@interface YaneodoPhotoPickerDelegate : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, copy) NSString* targetObject;
@property (nonatomic, copy) NSString* targetMethod;
@property (nonatomic, copy) NSString* outputPath;
@end

static YaneodoPhotoPickerDelegate* sActivePickerDelegate = nil;

@implementation YaneodoPhotoPickerDelegate

- (void)sendResult:(NSString*)value {
    NSString* target = self.targetObject ?: @"";
    NSString* method = self.targetMethod ?: @"";
    NSString* msg = value ?: @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        UnitySendMessage(target.UTF8String, method.UTF8String, msg.UTF8String);
        sActivePickerDelegate = nil;
    });
}

- (void)picker:(PHPickerViewController*)picker didFinishPicking:(NSArray<PHPickerResult*>*)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        [self sendResult:@""];
        return;
    }

    NSItemProvider* provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:[UIImage class]]) {
        [self sendResult:@"ERROR"];
        return;
    }

    NSString* destination = self.outputPath;
    [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError* error) {
        if (error != nil || ![object isKindOfClass:[UIImage class]]) {
            [self sendResult:@"ERROR"];
            return;
        }

        @autoreleasepool {
            UIImage* original = (UIImage*)object;
            CGSize srcSize = original.size;
            if (srcSize.width <= 0 || srcSize.height <= 0 || MAX(srcSize.width, srcSize.height) > 10000 ||
                (srcSize.width * srcSize.height) > 64000000.0) {
                [self sendResult:@"ERROR"];
                return;
            }

            // Downscale to max 1600px and render upright without EXIF/GPS metadata.
            CGFloat maxDim = MAX(srcSize.width, srcSize.height);
            CGFloat scale = maxDim > 1600.0 ? (1600.0 / maxDim) : 1.0;
            CGSize targetSize = CGSizeMake(MAX(1.0, floor(srcSize.width * scale)),
                                           MAX(1.0, floor(srcSize.height * scale)));

            UIGraphicsImageRendererFormat* format = [UIGraphicsImageRendererFormat defaultFormat];
            format.scale = 1.0;
            format.opaque = YES;
            UIGraphicsImageRenderer* renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:format];
            UIImage* upright = [renderer imageWithActions:^(UIGraphicsImageRendererContext* ctx) {
                [original drawInRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
            }];

            NSData* jpegData = UIImageJPEGRepresentation(upright, 0.95);
            if (jpegData == nil || jpegData.length > 16 * 1024 * 1024 ||
                ![jpegData writeToFile:destination atomically:YES]) {
                [self sendResult:@"ERROR"];
                return;
            }

            [self sendResult:destination];
        }
    }];
}

@end

extern "C" void YaneodoPickPhoto(const char* target, const char* method, const char* outputPath) {
    NSString* targetStr = target ? [NSString stringWithUTF8String:target] : @"";
    NSString* methodStr = method ? [NSString stringWithUTF8String:method] : @"";
    NSString* outputStr = outputPath ? [NSString stringWithUTF8String:outputPath] : @"";

    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController* root = UnityGetGLViewController();
        if (root == nil) {
            UnitySendMessage(targetStr.UTF8String, methodStr.UTF8String, "ERROR");
            return;
        }

        PHPickerConfiguration* config = [[PHPickerConfiguration alloc] init];
        config.selectionLimit = 1;
        config.filter = [PHPickerFilter imagesFilter];

        PHPickerViewController* picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        YaneodoPhotoPickerDelegate* delegate = [[YaneodoPhotoPickerDelegate alloc] init];
        delegate.targetObject = targetStr;
        delegate.targetMethod = methodStr;
        delegate.outputPath = outputStr;
        sActivePickerDelegate = delegate;
        picker.delegate = delegate;

        [root presentViewController:picker animated:YES completion:nil];
    });
}
