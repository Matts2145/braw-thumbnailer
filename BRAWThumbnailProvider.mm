#import "BRAWThumbnailProvider.h"
#import <Cocoa/Cocoa.h>
#import <AppKit/AppKit.h>
#import <os/log.h>
#include "BlackmagicRawAPI.h"

#include <string>
#include <vector>
#include <algorithm>
#include <cmath>

static const BlackmagicRawResourceFormat s_resourceFormat = blackmagicRawResourceFormatRGBAU8;

static os_log_t BRAWExtensionLog(void)
{
    static os_log_t log = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        log = os_log_create("com.custom.braw.thumbnailer", "extension");
    });
    return log;
}

class ExtensionCodecCallback : public IBlackmagicRawCallback
{
private:
    CGImageRef* m_imageRefDest;
    BlackmagicRawResolutionScale m_resolutionScale;

public:
    explicit ExtensionCodecCallback(CGImageRef* imageRefDest, BlackmagicRawResolutionScale resolutionScale)
        : m_imageRefDest(imageRefDest), m_resolutionScale(resolutionScale) {}
    virtual ~ExtensionCodecCallback() = default;

    virtual void ReadComplete(IBlackmagicRawJob* readJob, HRESULT result, IBlackmagicRawFrame* frame)
    {
        IBlackmagicRawJob* decodeAndProcessJob = nullptr;

        if (result == S_OK)
            result = frame->SetResourceFormat(s_resourceFormat);

        if (result == S_OK)
            result = frame->SetResolutionScale(m_resolutionScale);

        if (result == S_OK)
            result = frame->CreateJobDecodeAndProcessFrame(nullptr, nullptr, &decodeAndProcessJob);

        if (result == S_OK)
            result = decodeAndProcessJob->Submit();

        if (result != S_OK)
        {
            os_log_error(BRAWExtensionLog(), "[BRAWExtension] ReadComplete failed with HRESULT: 0x%08X", (unsigned int)result);
            if (decodeAndProcessJob)
                decodeAndProcessJob->Release();
        }

        if (readJob)
            readJob->Release();
    }

    virtual void ProcessComplete(IBlackmagicRawJob* job, HRESULT result, IBlackmagicRawProcessedImage* processedImage)
    {
        unsigned int width = 0;
        unsigned int height = 0;
        unsigned int sizeBytes = 0;
        void* imageData = nullptr;

        if (result == S_OK && processedImage != nullptr) result = processedImage->GetWidth(&width);
        if (result == S_OK && processedImage != nullptr) result = processedImage->GetHeight(&height);
        if (result == S_OK && processedImage != nullptr) result = processedImage->GetResourceSizeBytes(&sizeBytes);
        if (result == S_OK && processedImage != nullptr) result = processedImage->GetResource(&imageData);

        if (result == S_OK && width > 0 && height > 0 && imageData != nullptr && sizeBytes > 0) {
            const uint32_t bitsPerComponent = 8;
            const uint32_t bitsPerPixel     = 32;
            const uint32_t bytesPerRow      = (bitsPerPixel * width) / 8U;

            // Deep copy pixel data because job->Release() / clip->Release() invalidates imageData
            CFDataRef dataCopy = CFDataCreate(kCFAllocatorDefault, (const UInt8*)imageData, (CFIndex)sizeBytes);
            if (dataCopy != nullptr) {
                CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
                CGBitmapInfo bitmapInfo = kCGImageAlphaNoneSkipLast | kCGImageByteOrderDefault;
                CGDataProviderRef provider = CGDataProviderCreateWithCFData(dataCopy);

                if (space != nullptr && provider != nullptr) {
                    CGImageRef img = CGImageCreate(width, height, bitsPerComponent, bitsPerPixel, bytesPerRow, space, bitmapInfo, provider, nullptr, true, kCGRenderingIntentDefault);
                    if (img != nullptr) {
                        if (*m_imageRefDest != nullptr) {
                            CGImageRelease(*m_imageRefDest);
                        }
                        *m_imageRefDest = img; // Transfer ownership to caller
                    }
                }

                if (provider != nullptr) CGDataProviderRelease(provider);
                if (space != nullptr) CGColorSpaceRelease(space);
                CFRelease(dataCopy);
            }
        } else {
            os_log_error(BRAWExtensionLog(), "[BRAWExtension] ProcessComplete failed (HRESULT: 0x%08X, %ux%u, sizeBytes=%u)",
                         (unsigned int)result, width, height, sizeBytes);
        }

        if (job)
            job->Release();
    }

    virtual void DecodeComplete(IBlackmagicRawJob*, HRESULT) {}
    virtual void TrimProgress(IBlackmagicRawJob*, float) {}
    virtual void TrimComplete(IBlackmagicRawJob*, HRESULT) {}
    virtual void SidecarMetadataParseWarning(IBlackmagicRawClip*, CFStringRef, uint32_t, CFStringRef) {}
    virtual void SidecarMetadataParseError(IBlackmagicRawClip*, CFStringRef, uint32_t, CFStringRef) {}
    virtual void PreparePipelineComplete(void*, HRESULT) {}

    virtual HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, LPVOID*) { return E_NOTIMPL; }
    virtual ULONG STDMETHODCALLTYPE AddRef(void) { return 0; }
    virtual ULONG STDMETHODCALLTYPE Release(void) { return 0; }
};

@implementation BRAWThumbnailProvider

- (void)provideThumbnailForFileRequest:(QLFileThumbnailRequest *)request
                               handler:(void (^)(QLThumbnailReply * _Nullable reply, NSError * _Nullable error))handler
{
    @autoreleasepool {
        NSURL *fileURL = request.fileURL;
        NSString *filePath = fileURL.path;
        os_log_info(BRAWExtensionLog(), "[BRAWExtension] Started providing thumbnail for file: %{public}@", filePath);

        BOOL accessing = [fileURL startAccessingSecurityScopedResource];
        os_log_info(BRAWExtensionLog(), "[BRAWExtension] Security-scoped access: %{public}s", accessing ? "YES" : "NO");

        // Compute pixel dimensions and pick conservative scale to stay well under extension Jetsam limit
        CGFloat maxDimension = MAX(request.maximumSize.width * request.scale, request.maximumSize.height * request.scale);
        BlackmagicRawResolutionScale resolutionScale = (maxDimension > 512.0)
            ? blackmagicRawResolutionScaleQuarter
            : blackmagicRawResolutionScaleEighth;

        CGImageRef extractedImage = nullptr;

        IBlackmagicRawFactory* factory = nullptr;
        IBlackmagicRaw* codec = nullptr;
        IBlackmagicRawClip* clip = nullptr;
        IBlackmagicRawJob* readJob = nullptr;

        std::vector<CFStringRef> searchPaths;
        NSURL *extFrameworksURL = [[NSBundle mainBundle] privateFrameworksURL];
        if (extFrameworksURL) {
            searchPaths.push_back((__bridge CFStringRef)extFrameworksURL.path);
        }
        searchPaths.push_back(CFSTR("/Applications/Blackmagic RAW/Blackmagic RAW Player.app/Contents/Frameworks"));
        searchPaths.push_back(CFSTR("/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac/Libraries"));
        searchPaths.push_back(CFSTR("/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Frameworks"));

        do
        {
            for (CFStringRef path : searchPaths) {
                os_log_info(BRAWExtensionLog(), "[BRAWExtension] Trying factory path: %{public}@", (__bridge NSString*)path);
                factory = CreateBlackmagicRawFactoryInstanceFromPath(path);
                if (factory != nullptr) {
                    os_log_info(BRAWExtensionLog(), "[BRAWExtension] Loaded factory from: %{public}@", (__bridge NSString*)path);
                    break;
                }
            }

            if (factory == nullptr) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to load BRAW Factory from all search paths.");
                break;
            }

            HRESULT hr = factory->CreateCodec(&codec);
            if (hr != S_OK || codec == nullptr) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to create codec (0x%08X).", (unsigned int)hr);
                break;
            }

            // Force CPU pipeline inside sandboxed appex before OpenClip()
            IBlackmagicRawConfiguration* config = nullptr;
            if (codec->QueryInterface(IID_IBlackmagicRawConfiguration, (void**)&config) == S_OK && config != nullptr) {
                config->SetPipeline(blackmagicRawPipelineCPU, nullptr, nullptr);
                config->SetCPUThreads(2);
                config->Release();
            }

            CFStringRef clipName = (__bridge CFStringRef)filePath;
            HRESULT openRes = codec->OpenClip(clipName, &clip);
            if (openRes != S_OK || clip == nullptr) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to open BRAW clip (HRESULT: 0x%08X).", (unsigned int)openRes);
                break;
            }

            uint64_t frameCount = 0;
            clip->GetFrameCount(&frameCount);
            uint64_t targetFrame = (frameCount > 0) ? (frameCount / 2) : 0;
            os_log_info(BRAWExtensionLog(), "[BRAWExtension] Frame count: %llu, Target frame: %llu", frameCount, targetFrame);

            ExtensionCodecCallback callback(&extractedImage, resolutionScale);
            if (codec->SetCallback(&callback) != S_OK) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to set callback.");
                break;
            }

            if (clip->CreateJobReadFrame(targetFrame, &readJob) != S_OK || readJob == nullptr) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to create read job.");
                break;
            }

            if (readJob->Submit() != S_OK) {
                os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to submit read job.");
                readJob->Release();
                readJob = nullptr;
                break;
            }

            os_log_info(BRAWExtensionLog(), "[BRAWExtension] Flushing jobs...");
            codec->FlushJobs();
            os_log_info(BRAWExtensionLog(), "[BRAWExtension] Flush complete.");

        } while (0);

        if (clip != nullptr) clip->Release();
        if (codec != nullptr) codec->Release();
        if (factory != nullptr) factory->Release();

        if (accessing) {
            [fileURL stopAccessingSecurityScopedResource];
        }

        if (extractedImage != nullptr) {
            CGFloat imageWidth = (CGFloat)CGImageGetWidth(extractedImage);
            CGFloat imageHeight = (CGFloat)CGImageGetHeight(extractedImage);
            os_log_info(BRAWExtensionLog(), "[BRAWExtension] Success! Extracted frame image: %.0f x %.0f", imageWidth, imageHeight);

            CGFloat aspect = (imageHeight > 0.0) ? (imageWidth / imageHeight) : (16.0 / 9.0);
            CGFloat targetWidth = request.maximumSize.width;
            CGFloat targetHeight = request.maximumSize.height;
            if (targetWidth / targetHeight > aspect) {
                targetWidth = floor(targetHeight * aspect);
            } else {
                targetHeight = floor(targetWidth / aspect);
            }
            CGSize contextSize = CGSizeMake(MAX(1.0, targetWidth), MAX(1.0, targetHeight));

            id imageObj = CFBridgingRelease(extractedImage);
            extractedImage = nullptr;

            QLThumbnailReply *reply = [QLThumbnailReply replyWithContextSize:contextSize drawingBlock:^BOOL(CGContextRef context) {
                CGImageRef img = (__bridge CGImageRef)imageObj;
                CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
                CGContextDrawImage(context, CGRectMake(0, 0, contextSize.width, contextSize.height), img);
                return YES;
            }];

            handler(reply, nil);
        } else {
            os_log_error(BRAWExtensionLog(), "[BRAWExtension] Error: Failed to extract CGImageRef.");
            handler(nil, [NSError errorWithDomain:@"com.custom.braw.thumbnailer" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Failed to decode BRAW frame"}]);
        }
    }
}

@end
