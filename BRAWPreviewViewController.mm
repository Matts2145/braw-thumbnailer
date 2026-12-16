#import "BRAWPreviewViewController.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>
#include "BlackmagicRawAPI.h"

#include <atomic>
#include <cmath>
#include <vector>

static const BlackmagicRawResourceFormat s_previewResourceFormat = blackmagicRawResourceFormatRGBAU8;
static const CGFloat s_controlBarHeight = 44.0;

static os_log_t BRAWPreviewLog(void)
{
    static os_log_t log = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        log = os_log_create("com.custom.braw.thumbnailer", "preview");
    });
    return log;
}

class PreviewCodecCallback : public IBlackmagicRawCallback
{
private:
    CGImageRef* m_imageRefDest;
    BlackmagicRawResolutionScale m_resolutionScale;

public:
    explicit PreviewCodecCallback(CGImageRef* imageRefDest, BlackmagicRawResolutionScale resolutionScale)
        : m_imageRefDest(imageRefDest), m_resolutionScale(resolutionScale) {}
    virtual ~PreviewCodecCallback() = default;

    virtual void ReadComplete(IBlackmagicRawJob* readJob, HRESULT result, IBlackmagicRawFrame* frame)
    {
        IBlackmagicRawJob* decodeAndProcessJob = nullptr;

        if (result == S_OK && frame != nullptr)
            result = frame->SetResourceFormat(s_previewResourceFormat);

        if (result == S_OK && frame != nullptr)
            result = frame->SetResolutionScale(m_resolutionScale);

        if (result == S_OK && frame != nullptr)
            result = frame->CreateJobDecodeAndProcessFrame(nullptr, nullptr, &decodeAndProcessJob);

        if (result == S_OK && decodeAndProcessJob != nullptr)
            result = decodeAndProcessJob->Submit();

        if (result != S_OK)
        {
            os_log_error(BRAWPreviewLog(), "[BRAWPreview] ReadComplete failed with HRESULT: 0x%08X", (unsigned int)result);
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

            // Deep copy pixel data so job/clip cleanup never invalidates image backing bytes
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
                        *m_imageRefDest = img;
                    }
                }

                if (provider != nullptr) CGDataProviderRelease(provider);
                if (space != nullptr) CGColorSpaceRelease(space);
                CFRelease(dataCopy);
            }
        } else {
            os_log_error(BRAWPreviewLog(), "[BRAWPreview] ProcessComplete failed (HRESULT: 0x%08X, %ux%u, sizeBytes=%u)",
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

static NSString *FormatSeconds(double seconds)
{
    if (seconds < 0 || !std::isfinite(seconds)) {
        seconds = 0;
    }
    NSInteger totalSec = (NSInteger)llround(seconds);
    NSInteger mins = totalSec / 60;
    NSInteger secs = totalSec % 60;
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)mins, (long)secs];
}

@interface BRAWAspectImageView : NSImageView
@end

@implementation BRAWAspectImageView
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);
}
@end

@interface BRAWPreviewViewController () {
    dispatch_queue_t _decodeQueue;
    IBlackmagicRawFactory* _factory;
    IBlackmagicRaw* _codec;
    IBlackmagicRawClip* _clip;

    NSURL* _fileURL;
    BOOL _accessingSecurityScope;

    uint64_t _frameCount;
    double _frameRate;
    uint64_t _currentFrame;
    uint32_t _clipWidth;
    uint32_t _clipHeight;
    NSString* _cameraSummary;

    std::atomic<bool> _closed;
    std::atomic<bool> _isDecoding;
    std::atomic<int64_t> _pendingFrame;

    NSTimer* _playTimer;
    BOOL _isPlaying;

    NSImageView* _imageView;
    NSView* _controlBar;
    NSButton* _playButton;
    NSSlider* _scrubber;
    NSTextField* _infoLabel;
}
@end

@implementation BRAWPreviewViewController

- (instancetype)initWithNibName:(NSNibName)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _decodeQueue = dispatch_queue_create("com.custom.braw.preview.decode", DISPATCH_QUEUE_SERIAL);
        _factory = nullptr;
        _codec = nullptr;
        _clip = nullptr;
        _frameRate = 24.0;
        _closed.store(false);
        _isDecoding.store(false);
        _pendingFrame.store(-1);
    }
    return self;
}

- (void)dealloc
{
    [_playTimer invalidate];
    _playTimer = nil;
    _closed.store(true);
    [self teardownSDKOnCurrentOrQueueSync];
}

- (void)loadView
{
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 800, 480)];
    root.wantsLayer = YES;
    CGColorRef bgColor = CGColorCreateGenericRGB(0.07, 0.07, 0.08, 1.0);
    if (bgColor) {
        root.layer.backgroundColor = bgColor;
        CGColorRelease(bgColor);
    }

    _imageView = [[BRAWAspectImageView alloc] initWithFrame:NSMakeRect(0, s_controlBarHeight, 800, 480 - s_controlBarHeight)];
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    _imageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _imageView.imageAlignment = NSImageAlignCenter;
    _imageView.animates = NO;
    [_imageView setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_imageView setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [_imageView setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_imageView setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [root addSubview:_imageView];

    _controlBar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 800, s_controlBarHeight)];
    _controlBar.translatesAutoresizingMaskIntoConstraints = NO;
    _controlBar.wantsLayer = YES;
    CGColorRef barColor = CGColorCreateGenericRGB(0.11, 0.11, 0.12, 0.96);
    if (barColor) {
        _controlBar.layer.backgroundColor = barColor;
        CGColorRelease(barColor);
    }
    [root addSubview:_controlBar];

    _playButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    _playButton.translatesAutoresizingMaskIntoConstraints = NO;
    _playButton.bezelStyle = NSBezelStyleRegularSquare;
    _playButton.bordered = NO;
    _playButton.imagePosition = NSImageOnly;
    _playButton.contentTintColor = [NSColor whiteColor];
    _playButton.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:@"Play"];
    _playButton.target = self;
    _playButton.action = @selector(togglePlay:);
    [_controlBar addSubview:_playButton];

    _scrubber = [[NSSlider alloc] initWithFrame:NSZeroRect];
    _scrubber.translatesAutoresizingMaskIntoConstraints = NO;
    _scrubber.continuous = YES;
    _scrubber.minValue = 0;
    _scrubber.maxValue = 1;
    _scrubber.doubleValue = 0;
    _scrubber.target = self;
    _scrubber.action = @selector(scrubberChanged:);
    [_controlBar addSubview:_scrubber];

    _infoLabel = [NSTextField labelWithString:@"Loading BRAW..."];
    _infoLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _infoLabel.font = [NSFont monospacedDigitSystemFontOfSize:11.0 weight:NSFontWeightRegular];
    _infoLabel.textColor = [NSColor colorWithWhite:0.78 alpha:1.0];
    _infoLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _infoLabel.alignment = NSTextAlignmentRight;
    [_controlBar addSubview:_infoLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_controlBar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_controlBar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_controlBar.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [_controlBar.heightAnchor constraintEqualToConstant:s_controlBarHeight],

        [_imageView.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_imageView.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_imageView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_imageView.bottomAnchor constraintEqualToAnchor:_controlBar.topAnchor],

        [_playButton.leadingAnchor constraintEqualToAnchor:_controlBar.leadingAnchor constant:12.0],
        [_playButton.centerYAnchor constraintEqualToAnchor:_controlBar.centerYAnchor],
        [_playButton.widthAnchor constraintEqualToConstant:28.0],
        [_playButton.heightAnchor constraintEqualToConstant:28.0],

        [_scrubber.leadingAnchor constraintEqualToAnchor:_playButton.trailingAnchor constant:10.0],
        [_scrubber.centerYAnchor constraintEqualToAnchor:_controlBar.centerYAnchor],
        [_scrubber.widthAnchor constraintGreaterThanOrEqualToConstant:100.0],

        [_infoLabel.leadingAnchor constraintEqualToAnchor:_scrubber.trailingAnchor constant:12.0],
        [_infoLabel.trailingAnchor constraintEqualToAnchor:_controlBar.trailingAnchor constant:-14.0],
        [_infoLabel.centerYAnchor constraintEqualToAnchor:_controlBar.centerYAnchor]
    ]];

    [_scrubber setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_infoLabel setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_infoLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    self.view = root;
}

- (void)viewWillDisappear
{
    [super viewWillDisappear];
    [self stopPlayback];
    _closed.store(true);
    __weak BRAWPreviewViewController * weakSelf = self;
    dispatch_async(_decodeQueue, ^{
        __strong BRAWPreviewViewController * strongSelf = weakSelf;
        if (strongSelf) {
            [strongSelf releaseSDKResourcesUnsafe];
        }
    });
}

- (void)teardownSDKOnCurrentOrQueueSync
{
    IBlackmagicRawClip* clip = _clip;
    IBlackmagicRaw* codec = _codec;
    IBlackmagicRawFactory* factory = _factory;
    NSURL* fileURL = _fileURL;
    BOOL accessing = _accessingSecurityScope;

    _clip = nullptr;
    _codec = nullptr;
    _factory = nullptr;
    _fileURL = nil;
    _accessingSecurityScope = NO;

    if (clip != nullptr) clip->Release();
    if (codec != nullptr) codec->Release();
    if (factory != nullptr) factory->Release();
    if (accessing && fileURL != nil) {
        [fileURL stopAccessingSecurityScopedResource];
    }
}

// Must only be called on _decodeQueue
- (void)releaseSDKResourcesUnsafe
{
    if (_clip != nullptr) { _clip->Release(); _clip = nullptr; }
    if (_codec != nullptr) { _codec->Release(); _codec = nullptr; }
    if (_factory != nullptr) { _factory->Release(); _factory = nullptr; }
    if (_accessingSecurityScope && _fileURL != nil) {
        [_fileURL stopAccessingSecurityScopedResource];
        _accessingSecurityScope = NO;
    }
    _fileURL = nil;
}

- (NSString *)extractCameraSummaryFromClip:(IBlackmagicRawClip *)clip
{
    if (clip == nullptr) return @"";
    NSString *camera = nil;
    NSString *compression = nil;
    IBlackmagicRawMetadataIterator *metaIt = nullptr;
    if (clip->GetMetadataIterator(&metaIt) == S_OK && metaIt != nullptr) {
        while (metaIt->Next() == S_OK) {
            CFStringRef cfKey = nullptr;
            if (metaIt->GetKey(&cfKey) == S_OK && cfKey != nullptr) {
                NSString *key = (__bridge NSString *)cfKey;
                if ([key isEqualToString:@"camera_type"] || [key isEqualToString:@"braw_compression_ratio"]) {
                    Variant var;
                    VariantInit(&var);
                    if (metaIt->GetData(&var) == S_OK && var.vt == blackmagicRawVariantTypeString && var.bstrVal != nullptr) {
                        NSString *val = (__bridge NSString *)var.bstrVal;
                        if ([key isEqualToString:@"camera_type"]) camera = val;
                        else compression = val;
                    }
                    VariantClear(&var);
                }
                CFRelease(cfKey);
            }
            if (camera && compression) break;
        }
        metaIt->Release();
    }

    if (camera.length > 0 && compression.length > 0) {
        return [NSString stringWithFormat:@" • %@ (%@)", camera, compression];
    } else if (camera.length > 0) {
        return [NSString stringWithFormat:@" • %@", camera];
    }
    return @"";
}

// Must only be called on _decodeQueue
- (CGImageRef)decodeFrameUnsafe:(uint64_t)frameIndex
{
    if (_closed.load() || _clip == nullptr || _codec == nullptr) {
        return nullptr;
    }
    if (_frameCount > 0 && frameIndex >= _frameCount) {
        frameIndex = _frameCount - 1;
    }

    CGImageRef decodedImage = nullptr;
    PreviewCodecCallback callback(&decodedImage, blackmagicRawResolutionScaleQuarter);
    if (_codec->SetCallback(&callback) != S_OK) {
        return nullptr;
    }

    IBlackmagicRawJob *readJob = nullptr;
    if (_clip->CreateJobReadFrame(frameIndex, &readJob) != S_OK || readJob == nullptr) {
        return nullptr;
    }

    if (readJob->Submit() != S_OK) {
        readJob->Release();
        return nullptr;
    }

    _codec->FlushJobs();
    _codec->SetCallback(nullptr);
    return decodedImage;
}

- (void)preparePreviewOfFileAtURL:(NSURL *)url completionHandler:(void (^)(NSError * _Nullable))handler
{
    os_log_info(BRAWPreviewLog(), "[BRAWPreview] Preparing preview for: %{public}@", url.path);

    // Ensure view hierarchy exists on main thread
    if ([NSThread isMainThread]) {
        (void)self.view;
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            (void)self.view;
        });
    }

    _closed.store(false);
    __weak BRAWPreviewViewController * weakSelf = self;

    dispatch_async(_decodeQueue, ^{
        __strong BRAWPreviewViewController * strongSelf = weakSelf;
        if (!strongSelf) {
            handler([NSError errorWithDomain:@"com.custom.braw.thumbnailer" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Preview controller deallocated"}]);
            return;
        }

        [strongSelf releaseSDKResourcesUnsafe];

        strongSelf->_fileURL = url;
        strongSelf->_accessingSecurityScope = [url startAccessingSecurityScopedResource];
        os_log_info(BRAWPreviewLog(), "[BRAWPreview] Security-scoped access: %{public}s", strongSelf->_accessingSecurityScope ? "YES" : "NO");

        std::vector<CFStringRef> searchPaths;
        NSURL *extFrameworksURL = [[NSBundle mainBundle] privateFrameworksURL];
        if (extFrameworksURL) {
            searchPaths.push_back((__bridge CFStringRef)extFrameworksURL.path);
        }
        searchPaths.push_back(CFSTR("/Applications/Blackmagic RAW/Blackmagic RAW SDK/Mac/Libraries"));

        for (CFStringRef path : searchPaths) {
            strongSelf->_factory = CreateBlackmagicRawFactoryInstanceFromPath(path);
            if (strongSelf->_factory != nullptr) {
                os_log_info(BRAWPreviewLog(), "[BRAWPreview] Loaded factory from: %{public}@", (__bridge NSString*)path);
                break;
            }
        }

        if (strongSelf->_factory == nullptr ||
            strongSelf->_factory->CreateCodec(&strongSelf->_codec) != S_OK ||
            strongSelf->_codec == nullptr) {
            os_log_error(BRAWPreviewLog(), "[BRAWPreview] Failed to create Blackmagic RAW codec.");
            [strongSelf releaseSDKResourcesUnsafe];
            dispatch_async(dispatch_get_main_queue(), ^{
                handler([NSError errorWithDomain:@"com.custom.braw.thumbnailer" code:2 userInfo:@{NSLocalizedDescriptionKey: @"Failed to initialize BRAW decoder"}]);
            });
            return;
        }

        // Force CPU pipeline inside sandboxed appex before OpenClip()
        IBlackmagicRawConfiguration *config = nullptr;
        if (strongSelf->_codec->QueryInterface(IID_IBlackmagicRawConfiguration, (void**)&config) == S_OK && config != nullptr) {
            config->SetPipeline(blackmagicRawPipelineCPU, nullptr, nullptr);
            config->SetCPUThreads(4);
            config->Release();
        }

        CFStringRef clipPath = (__bridge CFStringRef)url.path;
        HRESULT openRes = strongSelf->_codec->OpenClip(clipPath, &strongSelf->_clip);
        if (openRes != S_OK || strongSelf->_clip == nullptr) {
            os_log_error(BRAWPreviewLog(), "[BRAWPreview] Failed to open clip (HRESULT: 0x%08X)", (unsigned int)openRes);
            [strongSelf releaseSDKResourcesUnsafe];
            dispatch_async(dispatch_get_main_queue(), ^{
                handler([NSError errorWithDomain:@"com.custom.braw.thumbnailer" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Failed to open BRAW clip"}]);
            });
            return;
        }

        uint64_t frameCount = 0;
        float frameRate = 24.0f;
        uint32_t recW = 0, recH = 0;

        strongSelf->_clip->GetFrameCount(&frameCount);
        strongSelf->_clip->GetFrameRate(&frameRate);
        if (frameRate <= 0.0f) frameRate = 24.0f;

        IBlackmagicRawClipResolutions *resolutions = nullptr;
        if (strongSelf->_clip->QueryInterface(IID_IBlackmagicRawClipResolutions, (void**)&resolutions) == S_OK && resolutions != nullptr) {
            resolutions->GetRecordedResolution(0, &recW, &recH);
            resolutions->Release();
        }

        strongSelf->_frameCount = frameCount;
        strongSelf->_frameRate = (double)frameRate;
        strongSelf->_clipWidth = recW;
        strongSelf->_clipHeight = recH;
        strongSelf->_cameraSummary = [strongSelf extractCameraSummaryFromClip:strongSelf->_clip];

        uint64_t targetFrame = (frameCount > 0) ? (frameCount / 2) : 0;
        strongSelf->_currentFrame = targetFrame;

        CGImageRef initialImg = [strongSelf decodeFrameUnsafe:targetFrame];
        if (initialImg == nullptr) {
            os_log_error(BRAWPreviewLog(), "[BRAWPreview] Failed to decode initial frame %llu", targetFrame);
            [strongSelf releaseSDKResourcesUnsafe];
            dispatch_async(dispatch_get_main_queue(), ^{
                handler([NSError errorWithDomain:@"com.custom.braw.thumbnailer" code:4 userInfo:@{NSLocalizedDescriptionKey: @"Failed to decode BRAW frame"}]);
            });
            return;
        }

        if (strongSelf->_clipWidth == 0 || strongSelf->_clipHeight == 0) {
            strongSelf->_clipWidth = (uint32_t)CGImageGetWidth(initialImg);
            strongSelf->_clipHeight = (uint32_t)CGImageGetHeight(initialImg);
        }

        CGFloat imgW = (CGFloat)CGImageGetWidth(initialImg);
        CGFloat imgH = (CGFloat)CGImageGetHeight(initialImg);
        id bridgedImg = CFBridgingRelease(initialImg);
        initialImg = nullptr;

        dispatch_async(dispatch_get_main_queue(), ^{
            CGImageRef cgImg = (__bridge CGImageRef)bridgedImg;
            strongSelf->_imageView.image = [[NSImage alloc] initWithCGImage:cgImg size:NSZeroSize];

            CGFloat aspect = (imgH > 0.0) ? (imgW / imgH) : (16.0 / 9.0);
            CGFloat maxW = 960.0;
            CGFloat maxH = 560.0;
            CGFloat contentW = maxW;
            CGFloat contentH = floor(contentW / aspect);
            if (contentH > maxH) {
                contentH = maxH;
                contentW = floor(contentH * aspect);
            }
            contentW = MAX(520.0, contentW);
            contentH = MAX(320.0, contentH) + s_controlBarHeight;
            strongSelf.preferredContentSize = NSMakeSize(contentW, contentH);

            if (frameCount <= 1) {
                strongSelf->_scrubber.minValue = 0;
                strongSelf->_scrubber.maxValue = 1;
                strongSelf->_scrubber.doubleValue = 0;
                strongSelf->_scrubber.enabled = NO;
                strongSelf->_playButton.enabled = NO;
            } else {
                strongSelf->_scrubber.minValue = 0;
                strongSelf->_scrubber.maxValue = (double)(frameCount - 1);
                strongSelf->_scrubber.doubleValue = (double)targetFrame;
                strongSelf->_scrubber.enabled = YES;
                strongSelf->_playButton.enabled = YES;
            }

            [strongSelf updateInfoLabelForFrame:targetFrame];
            os_log_info(BRAWPreviewLog(), "[BRAWPreview] Preview ready (%ux%u, %llu frames)",
                        strongSelf->_clipWidth, strongSelf->_clipHeight, frameCount);
            handler(nil);
        });
    });
}

- (void)updateInfoLabelForFrame:(uint64_t)frame
{
    double curSec = (_frameRate > 0.0) ? ((double)frame / _frameRate) : 0.0;
    double totSec = (_frameRate > 0.0) ? ((double)_frameCount / _frameRate) : 0.0;
    NSString *fpsStr = (fabs(_frameRate - round(_frameRate)) < 0.05)
        ? [NSString stringWithFormat:@"%.0f fps", _frameRate]
        : [NSString stringWithFormat:@"%.2f fps", _frameRate];

    _infoLabel.stringValue = [NSString stringWithFormat:@"%@ / %@ • %ux%u • %@%@",
                              FormatSeconds(curSec),
                              FormatSeconds(totSec),
                              _clipWidth,
                              _clipHeight,
                              fpsStr,
                              _cameraSummary ?: @""];
}

- (void)requestDecodeForFrame:(uint64_t)frame
{
    if (_closed.load() || _frameCount == 0) return;
    if (frame >= _frameCount) frame = _frameCount - 1;

    _currentFrame = frame;
    _pendingFrame.store((int64_t)frame);

    if (_isDecoding.exchange(true)) {
        return;
    }

    __weak BRAWPreviewViewController * weakSelf = self;
    dispatch_async(_decodeQueue, ^{
        __strong BRAWPreviewViewController * strongSelf = weakSelf;
        if (!strongSelf) return;

        while (!strongSelf->_closed.load()) {
            int64_t next = strongSelf->_pendingFrame.exchange(-1);
            if (next < 0) {
                strongSelf->_isDecoding.store(false);
                // Re-check once after clearing _isDecoding to avoid lost wakeups
                next = strongSelf->_pendingFrame.exchange(-1);
                if (next < 0) {
                    break;
                }
                if (strongSelf->_isDecoding.exchange(true)) {
                    break;
                }
            }

            CGImageRef frameImg = [strongSelf decodeFrameUnsafe:(uint64_t)next];
            if (frameImg != nullptr && !strongSelf->_closed.load()) {
                id bridged = CFBridgingRelease(frameImg);
                frameImg = nullptr;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!strongSelf->_closed.load()) {
                        CGImageRef cg = (__bridge CGImageRef)bridged;
                        strongSelf->_imageView.image = [[NSImage alloc] initWithCGImage:cg size:NSZeroSize];
                        [strongSelf updateInfoLabelForFrame:(uint64_t)next];
                    }
                });
            } else if (frameImg != nullptr) {
                CGImageRelease(frameImg);
            }
        }
        strongSelf->_isDecoding.store(false);
    });
}

- (IBAction)scrubberChanged:(id)sender
{
    uint64_t frame = (uint64_t)llround(_scrubber.doubleValue);
    [self updateInfoLabelForFrame:frame];
    [self requestDecodeForFrame:frame];
}

- (IBAction)togglePlay:(id)sender
{
    if (_isPlaying) {
        [self stopPlayback];
    } else {
        [self startPlayback];
    }
}

- (void)startPlayback
{
    if (_frameCount <= 1 || _closed.load()) return;
    _isPlaying = YES;
    _playButton.image = [NSImage imageWithSystemSymbolName:@"pause.fill" accessibilityDescription:@"Pause"];

    if (_currentFrame >= _frameCount - 1) {
        _currentFrame = 0;
        _scrubber.doubleValue = 0;
    }

    // Play smoothly within CPU decoding budget (~12-24 fps timer stepping frames proportionally if >24fps)
    double fps = (_frameRate > 1.0) ? _frameRate : 24.0;
    NSTimeInterval interval = 1.0 / MIN(fps, 15.0);
    uint64_t frameStep = (fps > 15.0) ? (uint64_t)llround(fps / 15.0) : 1;
    if (frameStep < 1) frameStep = 1;

    [_playTimer invalidate];
    __weak BRAWPreviewViewController * weakSelf = self;
    _playTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong BRAWPreviewViewController * strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_closed.load() || !strongSelf->_isPlaying) {
            [timer invalidate];
            return;
        }
        uint64_t nextFrame = strongSelf->_currentFrame + frameStep;
        if (nextFrame >= strongSelf->_frameCount) {
            nextFrame = 0;
        }
        strongSelf->_scrubber.doubleValue = (double)nextFrame;
        [strongSelf updateInfoLabelForFrame:nextFrame];
        [strongSelf requestDecodeForFrame:nextFrame];
    }];
}

- (void)stopPlayback
{
    _isPlaying = NO;
    [_playTimer invalidate];
    _playTimer = nil;
    if (_playButton) {
        _playButton.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:@"Play"];
    }
}

@end
