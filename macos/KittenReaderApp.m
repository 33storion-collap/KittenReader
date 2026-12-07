#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <WebKit/WebKit.h>
#import <PDFKit/PDFKit.h>
#import <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static NSString *const kAppVersion         = @"0.0.12";
static NSString *const kUILangKey          = @"KittenUILang";
static NSString *const kAppearanceKey      = @"KittenAppearance";
static NSString *const kThemeKey           = @"KittenTheme";          // smokyFire | pineEmber | obsidianPlum
static NSString *const kHideHairlinesKey   = @"KittenHideHairlines";  // BOOL (default NO)
static NSString *const kAutoUpdateKey      = @"KittenAutoUpdate";     // BOOL (default YES, 1x/day)
static NSString *const kLastUpdateTsKey    = @"KittenLastUpdateTs";   // double epoch
static NSString *const kLastLatestVerKey   = @"KittenLastLatestVer";
static NSString *const kOverlayOnKey       = @"KittenOverlayOn";
static NSString *const kOverlayVisKey      = @"KittenOverlayVisibility"; // background | always | off
static NSString *const kOverlayPosKey      = @"KittenOverlayPos";
static NSString *const kOverlayModeKey     = @"KittenOverlayMode";       // classic | mini
static NSString *const kOverlayEndKey      = @"KittenOverlayAfterEnd";   // fade | stay
static NSString *const kModelIdKey         = @"KittenModelId";
static NSString *const kSpeechLangKey      = @"KittenSpeechLang";
static NSString *const kVoiceKey           = @"KittenVoice";
static NSString *const kSpeedKey           = @"KittenSpeed";
static NSString *const kSentencePauseKey   = @"KittenSentencePause"; // tight | natural | relaxed
static NSString *const kModelQualityMapKey = @"KittenModelQualityMap"; // {backingRepoId: qualityId}
static NSString *const kModelNormalizeKey  = @"KittenModelNormalize"; // BOOL (default NO)
static NSString *const kIdleTtlKey         = @"KittenIdleTtlMode";   // auto | 60 | 300
static NSString *const kReaderFontSizeKey  = @"KittenReaderFontSize"; // sm | md | lg | xl
static NSString *const kCustomModelsKey    = @"KittenCustomModels";
static NSString *const kClonedVoicesKey    = @"KittenClonedVoices";
static NSString *const kActiveCloneIdKey       = @"KittenActiveCloneId";
static NSString *const kCustomCloneModelId     = @"__custom_voice_cloning__";
static NSString *const kSupertonic3ModelId     = @"Supertone/supertonic-3";
static NSString *const kSupertonic3LicenseKey  = @"KittenSupertonic3LicenseAccepted";
static NSString *const kAppGitHubRepoKey       = @"KittenAppGitHubRepo";
static NSString *const kDefaultAppGitHubRepo   = @"33storion-collap/KittenReader";
static NSString *const kExportFormatKey        = @"KittenExportFormat"; // m4a | wav16 | wav24
static NSString *const kExportLufsKey          = @"KittenExportLufs";   // BOOL (default YES = -16 LUFS)
static NSString *const kDocPositionsKey        = @"KittenDocPositions"; // {docKey: {chapter, word, ts}}
static NSString *const kHotKeyToggleCodeKey    = @"KittenHotKeyToggleCode";   // default 36 (Return)
static NSString *const kHotKeyToggleModsKey    = @"KittenHotKeyToggleMods";   // default optionKey | shiftKey
static NSString *const kHotKeyPrepareCodeKey   = @"KittenHotKeyPrepareCode";  // default 9 (V)
static NSString *const kHotKeyPrepareModsKey   = @"KittenHotKeyPrepareMods";  // default optionKey | shiftKey

static const UInt32 kDefaultToggleHotKeyCode  = 36; // kVK_Return
static const UInt32 kDefaultToggleHotKeyMods  = (optionKey | shiftKey);
static const UInt32 kDefaultPrepareHotKeyCode = 9;  // kVK_ANSI_V
static const UInt32 kDefaultPrepareHotKeyMods = (optionKey | shiftKey);

static BOOL isEnglishUI(void) {
    NSString *lang = [[NSUserDefaults standardUserDefaults] stringForKey:kUILangKey];
    return (lang.length == 0) ? YES : [lang isEqualToString:@"en"];
}

static NSString *L(NSString *de, NSString *en) {
    return isEnglishUI() ? en : de;
}

static NSString *projectHomeDir(void) {
    NSString *env = NSProcessInfo.processInfo.environment[@"KITTEN_READER_HOME"];
    return (env.length > 0) ? env : [[@__FILE__ stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
}

static NSString *kittenReadBinaryPath(void) {
    NSString *bundled = [[NSBundle mainBundle] pathForAuxiliaryExecutable:@"kitten-read"];
    if (bundled && [[NSFileManager defaultManager] isExecutableFileAtPath:bundled]) return bundled;
    return [projectHomeDir() stringByAppendingPathComponent:@"target/release/kitten-read"];
}

static BOOL isBundledStandaloneRuntime(void) {
    NSString *bundled = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"runtime/bin/python"];
    return (bundled.length > 0 && [[NSFileManager defaultManager] isExecutableFileAtPath:bundled]);
}

static NSString *venvPythonPath(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundled = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"runtime/bin/python"];
    if (bundled && [fm isExecutableFileAtPath:bundled]) return bundled;
    return [projectHomeDir() stringByAppendingPathComponent:@".venv-onnx/bin/python"];
}

static NSString *docImportScriptPath(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundled = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"daemon/doc_import.py"];
    if (bundled && [fm fileExistsAtPath:bundled]) return bundled;
    return [projectHomeDir() stringByAppendingPathComponent:@"daemon/doc_import.py"];
}

static NSString *sha256ShortHex(NSString *input) {
    NSData *d = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:24];
    for (int i = 0; i < 12; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// ============================================================================
// KittenAudioStreamer: Low-latency AVAudioEngine PCM streaming server
// (AVAudioPlayerNode -> AVAudioUnitTimePitch -> mainMixerNode) over audio.sock.
// Enables sub-chunk causal streaming from Pure-MLX S3Gen with pitch-preserving
// time-stretch (0.9x-1.6x), zero temp WAVs, and 0 ms immediate stop.
// ============================================================================
static BOOL readExactFD(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t got = 0;
    while (got < len) {
        ssize_t n = read(fd, p + got, len - got);
        if (n < 0) {
            if (errno == EINTR) continue;
            return NO;
        }
        if (n == 0) return NO;
        got += (size_t)n;
    }
    return YES;
}

static NSString *readLineFD(int fd) {
    NSMutableData *data = [NSMutableData dataWithCapacity:64];
    char ch = 0;
    while (data.length < 4096) {
        ssize_t n = read(fd, &ch, 1);
        if (n < 0) {
            if (errno == EINTR) continue;
            return nil;
        }
        if (n == 0) return nil;
        if (ch == '\n') break;
        if (ch != '\r') [data appendBytes:&ch length:1];
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static BOOL writeStrFD(int fd, const char *s) {
    size_t len = strlen(s);
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = write(fd, s + sent, len - sent);
        if (n < 0) {
            if (errno == EINTR) continue;
            return NO;
        }
        if (n == 0) return NO;
        sent += (size_t)n;
    }
    return YES;
}

// Soft-knee -1.0 dBTP limiter for float PCM buffers rendered by AVAudioUnitTimePitch,
// preventing phase-vocoder transient overshoots from hard-clipping 16-bit WAV output.
static void softLimitFloatBuffer(AVAudioPCMBuffer *buf) {
    if (!buf || buf.frameLength == 0 || !buf.floatChannelData) return;
    const float ceilVal = 0.89125f; // -1.0 dBTP
    const float thresh = ceilVal * 0.85f;
    const float knee = ceilVal * 0.15f;
    const AVAudioChannelCount chCount = buf.format.channelCount;
    const AVAudioFrameCount frames = buf.frameLength;
    for (AVAudioChannelCount ch = 0; ch < chCount; ch++) {
        float *samples = buf.floatChannelData[ch];
        for (AVAudioFrameCount i = 0; i < frames; i++) {
            float v = samples[i];
            float ab = fabsf(v);
            if (ab > thresh) {
                float limited = thresh + knee * tanhf((ab - thresh) / knee);
                samples[i] = (v >= 0.0f) ? limited : -limited;
            }
        }
    }
}

// Pitch-preserving offline time-stretch via AVAudioEngine + AVAudioUnitTimePitch.
// Matches live playback DSP 1:1 with zero external dependencies for Ternary, Voice Cloning,
// and custom KITTEN2 models across any sample rate or channel count.
static BOOL timeStretchWavOffline(NSString *inPath, NSString *outPath, float rate) {
    if (inPath.length == 0 || outPath.length == 0) return NO;
    float clamped = fminf(2.0f, fmaxf(0.5f, rate));
    NSFileManager *fm = [NSFileManager defaultManager];
    if (fabsf(clamped - 1.0f) <= 0.02f) {
        if ([inPath isEqualToString:outPath]) return YES;
        [fm removeItemAtPath:outPath error:nil];
        return [fm copyItemAtPath:inPath toPath:outPath error:nil];
    }

    NSError *err = nil;
    NSURL *inURL = [NSURL fileURLWithPath:inPath];
    AVAudioFile *inFile = [[AVAudioFile alloc] initForReading:inURL error:&err];
    if (!inFile || err) return NO;

    AVAudioFormat *inFmt = inFile.processingFormat;
    AVAudioFramePosition inFrames = inFile.length;
    if (inFrames <= 0) {
        [fm removeItemAtPath:outPath error:nil];
        return [fm copyItemAtPath:inPath toPath:outPath error:nil];
    }

    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    AVAudioPlayerNode *player = [[AVAudioPlayerNode alloc] init];
    AVAudioUnitTimePitch *timePitch = [[AVAudioUnitTimePitch alloc] init];
    timePitch.rate = clamped;
    timePitch.pitch = 0.0f;
    timePitch.overlap = 8.0f;

    [engine attachNode:player];
    [engine attachNode:timePitch];
    [engine connect:player to:timePitch format:inFmt];
    [engine connect:timePitch to:engine.mainMixerNode format:inFmt];

    const AVAudioFrameCount maxFrames = 4096;
    if (![engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline
                                    format:inFmt
                         maximumFrameCount:maxFrames
                                     error:&err] || err) {
        return NO;
    }

    [player scheduleFile:inFile atTime:nil completionHandler:nil];
    if (![engine startAndReturnError:&err] || err) return NO;
    [player play];

    [fm removeItemAtPath:outPath error:nil];
    NSDictionary *outSettings = @{
        AVFormatIDKey: @(kAudioFormatLinearPCM),
        AVSampleRateKey: @(inFmt.sampleRate),
        AVNumberOfChannelsKey: @(inFmt.channelCount),
        AVLinearPCMBitDepthKey: @16,
        AVLinearPCMIsFloatKey: @NO,
        AVLinearPCMIsBigEndianKey: @NO,
        AVLinearPCMIsNonInterleaved: @NO,
    };
    AVAudioFile *outFile = [[AVAudioFile alloc] initForWriting:[NSURL fileURLWithPath:outPath]
                                                      settings:outSettings
                                                  commonFormat:AVAudioPCMFormatFloat32
                                                   interleaved:NO
                                                         error:&err];
    if (!outFile || err) {
        [player stop];
        [engine stop];
        return NO;
    }

    AVAudioFramePosition targetFrames = MAX(1, (AVAudioFramePosition)llround((double)inFrames / (double)clamped));
    AVAudioFramePosition latencyFrames = MAX(0, (AVAudioFramePosition)llround(timePitch.latency * inFmt.sampleRate));
    AVAudioFramePosition remaining = targetFrames + latencyFrames;
    AVAudioFramePosition toSkip = latencyFrames;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:engine.manualRenderingFormat
                                                          frameCapacity:maxFrames];
    BOOL ok = YES;
    while (remaining > 0) {
        AVAudioFrameCount chunk = (AVAudioFrameCount)MIN((AVAudioFramePosition)maxFrames, remaining);
        AVAudioEngineManualRenderingStatus status = [engine renderOffline:chunk toBuffer:buf error:&err];
        if (status == AVAudioEngineManualRenderingStatusSuccess) {
            AVAudioFrameCount got = buf.frameLength;
            if (got == 0) break;
            remaining -= got;
            if (toSkip > 0) {
                if (toSkip >= got) {
                    toSkip -= got;
                    continue;
                }
                AVAudioFrameCount keep = got - (AVAudioFrameCount)toSkip;
                AVAudioPCMBuffer *trimmed = [[AVAudioPCMBuffer alloc] initWithPCMFormat:buf.format frameCapacity:keep];
                trimmed.frameLength = keep;
                for (AVAudioChannelCount ch = 0; ch < buf.format.channelCount; ch++) {
                    memcpy(trimmed.floatChannelData[ch], buf.floatChannelData[ch] + toSkip, keep * sizeof(float));
                }
                toSkip = 0;
                softLimitFloatBuffer(trimmed);
                if (![outFile writeFromBuffer:trimmed error:&err]) { ok = NO; break; }
            } else {
                softLimitFloatBuffer(buf);
                if (![outFile writeFromBuffer:buf error:&err]) { ok = NO; break; }
            }
        } else if (status == AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode) {
            break;
        } else {
            ok = NO;
            break;
        }
    }

    [player stop];
    [engine stop];
    if (!ok) [fm removeItemAtPath:outPath error:nil];
    return ok;
}

@interface KittenAudioStreamer : NSObject
- (void)start;
- (void)stopImmediate;
- (void)teardown;
@end

@implementation KittenAudioStreamer {
    AVAudioEngine *_engine;
    AVAudioPlayerNode *_player;
    AVAudioUnitTimePitch *_timePitch;
    double _configuredSR;
    dispatch_queue_t _audioQueue;
    NSLock *_lock;
    uint64_t _sessionGen;
    NSInteger _pendingBuffers;
    NSInteger _waitTarget;
    BOOL _draining;
    dispatch_semaphore_t _drainSem;
    int _listenFD;
    NSString *_sockPath;
    BOOL _closed;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _audioQueue = dispatch_queue_create("com.kittenreader.audiostream", DISPATCH_QUEUE_SERIAL);
        _lock = [[NSLock alloc] init];
        _listenFD = -1;
        _sockPath = [NSHomeDirectory() stringByAppendingPathComponent:@".kitten-reader/audio.sock"];
    }
    return self;
}

- (BOOL)ensureEngineSampleRateOnAudioQueue:(double)sr rate:(float)rate {
    if (sr < 8000.0 || sr > 96000.0) sr = 24000.0;
    float clampedRate = fmaxf(0.5f, fminf(2.5f, rate));
    BOOL rebuild = (!_engine || fabs(_configuredSR - sr) > 1.0);
    @try {
        if (rebuild) {
            if (_engine) {
                [_player stop];
                [_engine stop];
            }
            _engine = [[AVAudioEngine alloc] init];
            _player = [[AVAudioPlayerNode alloc] init];
            _timePitch = [[AVAudioUnitTimePitch alloc] init];
            [_engine attachNode:_player];
            [_engine attachNode:_timePitch];
            AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:sr channels:1];
            [_engine connect:_player to:_timePitch format:fmt];
            [_engine connect:_timePitch to:_engine.mainMixerNode format:fmt];
            _configuredSR = sr;
        }
        if (_player) {
            [_player stop];
        }
        BOOL bypassPitch = (fabsf(clampedRate - 1.0f) <= 0.02f);
        _timePitch.bypass = bypassPitch;
        _timePitch.rate = bypassPitch ? 1.0f : clampedRate;
        _timePitch.pitch = 0.0f;
        _timePitch.overlap = 8.0f;
        [_timePitch reset];
        if (!_engine.isRunning) {
            NSError *err = nil;
            if (![_engine startAndReturnError:&err]) {
                _engine = nil;
                _player = nil;
                _timePitch = nil;
                _configuredSR = 0.0;
                return NO;
            }
        }
        return YES;
    } @catch (NSException *ex) {
        (void)ex;
        _engine = nil;
        _player = nil;
        _timePitch = nil;
        _configuredSR = 0.0;
        return NO;
    }
}

- (void)stopImmediate {
    // Bump generation & wake any DRAIN waiter under _lock ONLY (never hold _lock while calling AVAudioPlayerNode!).
    [_lock lock];
    _sessionGen++;
    _pendingBuffers = 0;
    _waitTarget = 0;
    dispatch_semaphore_t sem = _drainSem;
    _draining = NO;
    _drainSem = nil;
    [_lock unlock];
    if (sem) dispatch_semaphore_signal(sem);

    dispatch_sync(_audioQueue, ^{
        @try {
            if (self->_player) {
                [self->_player stop];
            }
        } @catch (NSException *ex) { (void)ex; }
    });
}

- (void)handleClientFD:(int)cfd {
    uint64_t myGen = 0;
    double curSR = 24000.0;
    while (YES) {
        NSString *line = readLineFD(cfd);
        if (!line) break;
        NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
        NSString *cmd = parts.firstObject ?: @"";

        if ([cmd isEqualToString:@"STOP"]) {
            [self stopImmediate];
            writeStrFD(cfd, "OK\n");
            break;
        } else if ([cmd isEqualToString:@"OPEN"] && parts.count >= 3) {
            double sr = [parts[1] doubleValue];
            float rate = [parts[2] floatValue];
            if (sr <= 0.0) sr = 24000.0;
            if (rate <= 0.0f) rate = 1.0f;
            curSR = sr;

            [_lock lock];
            _sessionGen++;
            myGen = _sessionGen;
            _pendingBuffers = 0;
            _waitTarget = 0;
            dispatch_semaphore_t oldSem = _drainSem;
            _draining = NO;
            _drainSem = nil;
            [_lock unlock];
            if (oldSem) dispatch_semaphore_signal(oldSem);

            __block BOOL ok = NO;
            dispatch_sync(_audioQueue, ^{
                @try {
                    ok = [self ensureEngineSampleRateOnAudioQueue:sr rate:rate];
                    if (ok && self->_player && self->_engine.isRunning) {
                        [self->_player stop];
                        [self->_player play];
                    } else {
                        ok = NO;
                    }
                } @catch (NSException *ex) {
                    (void)ex;
                    ok = NO;
                }
            });
            if (!writeStrFD(cfd, ok ? "OK\n" : "ERR\n") || !ok) break;
        } else if ([cmd isEqualToString:@"PCM"] && parts.count >= 2) {
            NSInteger byteLen = [parts[1] integerValue];
            if (byteLen <= 0 || byteLen > 32 * 1024 * 1024 || (byteLen % 2) != 0) {
                writeStrFD(cfd, "ERR\n");
                break;
            }
            NSMutableData *raw = [NSMutableData dataWithLength:(NSUInteger)byteLen];
            if (!readExactFD(cfd, raw.mutableBytes, (size_t)byteLen)) break;

            AVAudioFrameCount frames = (AVAudioFrameCount)(byteLen / 2);
            AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:curSR channels:1];
            AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:frames];
            buf.frameLength = frames;
            const int16_t *src = (const int16_t *)raw.bytes;
            float *dst = buf.floatChannelData[0];
            for (AVAudioFrameCount i = 0; i < frames; i++) {
                dst[i] = (float)src[i] / 32768.0f;
            }

            [_lock lock];
            BOOL valid = (myGen != 0 && myGen == _sessionGen);
            if (valid) {
                _pendingBuffers++;
            }
            [_lock unlock];

            __block BOOL scheduled = NO;
            if (valid) {
                __weak KittenAudioStreamer *weakSelf = self;
                uint64_t capturedGen = myGen;
                dispatch_sync(_audioQueue, ^{
                    [self->_lock lock];
                    BOOL stillValid = (capturedGen == self->_sessionGen);
                    [self->_lock unlock];
                    if (!stillValid || !self->_player || !self->_engine || !self->_engine.isRunning || fabs(self->_configuredSR - curSR) > 1.0) {
                        [self->_lock lock];
                        if (capturedGen == self->_sessionGen && self->_pendingBuffers > 0) self->_pendingBuffers--;
                        [self->_lock unlock];
                        return;
                    }
                    @try {
                        [self->_player scheduleBuffer:buf
                               completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
                                    completionHandler:^(AVAudioPlayerNodeCompletionCallbackType cbType) {
                                        (void)cbType;
                                        KittenAudioStreamer *s = weakSelf;
                                        if (!s) return;
                                        [s->_lock lock];
                                        dispatch_semaphore_t wake = nil;
                                        if (capturedGen == s->_sessionGen && s->_pendingBuffers > 0) {
                                            s->_pendingBuffers--;
                                            if (s->_pendingBuffers <= s->_waitTarget && s->_draining) {
                                                s->_draining = NO;
                                                wake = s->_drainSem;
                                                s->_drainSem = nil;
                                            }
                                        }
                                        [s->_lock unlock];
                                        if (wake) dispatch_semaphore_signal(wake);
                                    }];
                        scheduled = YES;
                    } @catch (NSException *ex) {
                        (void)ex;
                        [self->_lock lock];
                        if (capturedGen == self->_sessionGen && self->_pendingBuffers > 0) self->_pendingBuffers--;
                        [self->_lock unlock];
                    }
                });
            }
            BOOL okSend = (valid && scheduled);
            if (!writeStrFD(cfd, okSend ? "OK\n" : "STOPPED\n") || !okSend) break;
        } else if ([cmd isEqualToString:@"WAIT_PREV"] || [cmd isEqualToString:@"DRAIN"]) {
            BOOL isWaitPrev = [cmd isEqualToString:@"WAIT_PREV"];
            NSInteger targetPending = isWaitPrev ? 1 : 0;
            dispatch_semaphore_t waitSem = nil;
            BOOL stopped = NO;
            [_lock lock];
            if (myGen == 0 || myGen != _sessionGen) {
                stopped = YES;
            } else if (_pendingBuffers > targetPending) {
                waitSem = dispatch_semaphore_create(0);
                _drainSem = waitSem;
                _waitTarget = targetPending;
                _draining = YES;
            }
            [_lock unlock];
            if (waitSem) {
                dispatch_semaphore_wait(waitSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(90.0 * NSEC_PER_SEC)));
                [_lock lock];
                stopped = (myGen != _sessionGen);
                [_lock unlock];
            }
            if (!writeStrFD(cfd, stopped ? "STOPPED\n" : "OK\n") || stopped || !isWaitPrev) break;
        } else {
            writeStrFD(cfd, "ERR\n");
            break;
        }
    }
    close(cfd);
}

- (void)start {
    NSString *dir = [_sockPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:@{NSFilePosixPermissions: @0700}
                                                    error:nil];
    unlink(_sockPath.UTF8String);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return;
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strlcpy(addr.sun_path, _sockPath.UTF8String, sizeof(addr.sun_path));
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return;
    }
    chmod(_sockPath.UTF8String, 0600);
    if (listen(fd, 8) != 0) {
        close(fd);
        unlink(_sockPath.UTF8String);
        return;
    }
    _listenFD = fd;
    _closed = NO;
    __weak KittenAudioStreamer *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        while (YES) {
            KittenAudioStreamer *s = weakSelf;
            if (!s || s->_closed || s->_listenFD < 0) break;
            int cfd = accept(s->_listenFD, NULL, NULL);
            if (cfd < 0) {
                if (s->_closed) break;
                continue;
            }
            int noSigPipe = 1;
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, sizeof(noSigPipe));
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                [s handleClientFD:cfd];
            });
        }
    });
}

- (void)teardown {
    _closed = YES;
    [self stopImmediate];
    if (_listenFD >= 0) {
        close(_listenFD);
        _listenFD = -1;
    }
    if (_sockPath.length > 0) {
        unlink(_sockPath.UTF8String);
    }
    dispatch_sync(_audioQueue, ^{
        if (self->_engine) {
            [self->_engine stop];
            self->_engine = nil;
            self->_player = nil;
            self->_timePitch = nil;
        }
    });
}

@end

static NSString *voicesStorageDir(void) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@".kitten-reader/voices"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:@{NSFilePosixPermissions: @0700}
                                                    error:nil];
    return dir;
}

static BOOL isOwnedVoiceSamplePath(NSString *path) {
    if (path.length == 0 || [path containsString:@".."]) return NO;
    NSString *stdPath = [[path stringByResolvingSymlinksInPath] stringByStandardizingPath];
    NSString *prefix = [[[voicesStorageDir() stringByResolvingSymlinksInPath] stringByStandardizingPath] stringByAppendingString:@"/"];
    return [stdPath hasPrefix:prefix];
}

static double audioFileDurationSeconds(NSString *path) {
    if (path.length == 0) return 0.0;
    NSURL *url = [NSURL fileURLWithPath:path];
    AVAudioFile *af = [[AVAudioFile alloc] initForReading:url error:nil];
    if (!af || af.processingFormat.sampleRate <= 0.0) return 0.0;
    return (double)af.length / af.processingFormat.sampleRate;
}

static NSString *fileSHA256Hex(NSString *path) {
    if (path.length == 0) return nil;
    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    if (!stream) return nil;
    [stream open];
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    uint8_t buf[65536];
    while ([stream hasBytesAvailable]) {
        NSInteger n = [stream read:buf maxLength:sizeof(buf)];
        if (n < 0) { [stream close]; return nil; }
        if (n == 0) break;
        CC_SHA256_Update(&ctx, buf, (CC_LONG)n);
    }
    [stream close];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

static BOOL isVoiceSampleRefCached(NSString *path, BOOL normalized) {
    if (path.length == 0) return NO;
    NSString *sha = fileSHA256Hex(path);
    if (sha.length == 0) return NO;
    NSString *refDir = [NSHomeDirectory() stringByAppendingPathComponent:@".kitten-reader/voices/.refcache"];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (normalized) {
        return [fm fileExistsAtPath:[refDir stringByAppendingPathComponent:[NSString stringWithFormat:@"cond_mlx_norm_%@.npz", sha]]];
    }
    return [fm fileExistsAtPath:[refDir stringByAppendingPathComponent:[NSString stringWithFormat:@"cond_mlx_%@.npz", sha]]]
        || [fm fileExistsAtPath:[refDir stringByAppendingPathComponent:[NSString stringWithFormat:@"cond_std_%@.npz", sha]]];
}

static NSDictionary *analyzeVoiceSampleQuality(NSString *path) {
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return @{
            @"state": @"invalid",
            @"durationSec": @0.0,
            @"reasonDE": @"Audiodatei konnte nicht gelesen werden.",
            @"reasonEN": @"Audio file could not be read."
        };
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    AVAudioFile *af = [[AVAudioFile alloc] initForReading:url error:nil];
    if (!af || af.processingFormat.sampleRate <= 0.0 || af.length <= 0) {
        return @{
            @"state": @"invalid",
            @"durationSec": @0.0,
            @"reasonDE": @"Ungültiges oder leeres Audioformat.",
            @"reasonEN": @"Invalid or empty audio format."
        };
    }
    double sr = af.processingFormat.sampleRate;
    double dur = (double)af.length / sr;
    AVAudioFrameCount maxFrames = (AVAudioFrameCount)MIN((AVAudioFramePosition)(sr * 35.0), af.length);
    AVAudioFormat *pcmFmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:sr channels:af.processingFormat.channelCount];
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:pcmFmt frameCapacity:MIN(maxFrames, (AVAudioFrameCount)65536)];
    double sumSq = 0.0;
    NSUInteger totalSamples = 0;
    NSUInteger clippedSamples = 0;
    AVAudioFrameCount remaining = maxFrames;
    while (remaining > 0) {
        buf.frameLength = 0;
        AVAudioFrameCount toRead = MIN(remaining, buf.frameCapacity);
        NSError *rerr = nil;
        if (![af readIntoBuffer:buf frameCount:toRead error:&rerr] || buf.frameLength == 0) break;
        float *ch0 = buf.floatChannelData ? buf.floatChannelData[0] : NULL;
        if (ch0) {
            for (AVAudioFrameCount i = 0; i < buf.frameLength; i++) {
                float v = ch0[i];
                sumSq += (double)v * (double)v;
                if (fabsf(v) >= 0.99f) clippedSamples++;
            }
            totalSamples += buf.frameLength;
        }
        remaining -= buf.frameLength;
    }
    double rms = (totalSamples > 0) ? sqrt(sumSq / (double)totalSamples) : 0.0;
    double clipRatio = (totalSamples > 0) ? ((double)clippedSamples / (double)totalSamples) : 0.0;
    NSInteger secs = (NSInteger)llround(dur);

    if (dur < 3.0) {
        return @{
            @"state": @"invalid",
            @"durationSec": @(dur),
            @"reasonDE": [NSString stringWithFormat:@"Zu kurz (%ld s) · mindestens 3 s (optimal 5-30 s).", (long)secs],
            @"reasonEN": [NSString stringWithFormat:@"Too short (%ld s) · minimum 3 s (5-30 s recommended).", (long)secs]
        };
    }
    if (rms < 0.004) {
        return @{
            @"state": @"invalid",
            @"durationSec": @(dur),
            @"reasonDE": @"Kaum Sprache hörbar (Stille) · bitte deutlicher sprechen.",
            @"reasonEN": @"Almost silent · please speak more clearly."
        };
    }
    if (clipRatio > 0.02) {
        return @{
            @"state": @"invalid",
            @"durationSec": @(dur),
            @"reasonDE": @"Stark übersteuert (Clipping) · etwas leiser aufnehmen.",
            @"reasonEN": @"Heavy clipping · record slightly quieter."
        };
    }
    if (dur < 5.0) {
        return @{
            @"state": @"warn",
            @"durationSec": @(dur),
            @"reasonDE": [NSString stringWithFormat:@"Etwas kurz (%ld s) · 5-15 s klingen stabiler.", (long)secs],
            @"reasonEN": [NSString stringWithFormat:@"Slightly short (%ld s) · 5-15 s sounds more stable.", (long)secs]
        };
    }
    if (dur > 30.5) {
        return @{
            @"state": @"warn",
            @"durationSec": @(dur),
            @"reasonDE": [NSString stringWithFormat:@"Lang (%ld s) · nur die ersten 10-30 s werden genutzt.", (long)secs],
            @"reasonEN": [NSString stringWithFormat:@"Long (%ld s) · only the first 10-30 s are used.", (long)secs]
        };
    }
    if (rms < 0.015) {
        return @{
            @"state": @"warn",
            @"durationSec": @(dur),
            @"reasonDE": [NSString stringWithFormat:@"Etwas leise (%ld s) · näher ans Mikrofon sprechen.", (long)secs],
            @"reasonEN": [NSString stringWithFormat:@"Slightly quiet (%ld s) · move closer to the mic.", (long)secs]
        };
    }
    if (clipRatio > 0.003) {
        return @{
            @"state": @"warn",
            @"durationSec": @(dur),
            @"reasonDE": [NSString stringWithFormat:@"Leicht übersteuert (%ld s) · nutzbar, leiser klingt klarer.", (long)secs],
            @"reasonEN": [NSString stringWithFormat:@"Mild clipping (%ld s) · usable, quieter sounds cleaner.", (long)secs]
        };
    }
    return @{
        @"state": @"ok",
        @"durationSec": @(dur),
        @"reasonDE": [NSString stringWithFormat:@"Gute Aufnahme (%ld s) · klarer Pegel.", (long)secs],
        @"reasonEN": [NSString stringWithFormat:@"Good sample (%ld s) · clean level.", (long)secs]
    };
}

static NSString *ttsServerScriptPath(void) {
    NSString *bundled = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"daemon/tts_server.py"];
    if (bundled && [[NSFileManager defaultManager] fileExistsAtPath:bundled]) return bundled;
    return [projectHomeDir() stringByAppendingPathComponent:@"daemon/tts_server.py"];
}

static NSDictionary *nativeDefaultModelEstimates(void) {
    NSUInteger ramGB = (NSUInteger)llround((double)NSProcessInfo.processInfo.physicalMemory / (1024.0 * 1024.0 * 1024.0));
    NSString *ternaryFit = (ramGB <= 10) ? @"tight" : ((ramGB <= 16) ? @"good" : @"optimal");
    return @{
        @"KittenML/kitten-tts-2-nano": @{@"ttfaMs": @270, @"ramMB": @104, @"downloadMB": @40, @"fit": @"optimal"},
        @"KittenML/kitten-tts-2-mini": @{@"ttfaMs": @850, @"ramMB": @176, @"downloadMB": @97, @"fit": @"optimal"},
        kSupertonic3ModelId: @{@"ttfaMs": @725, @"ramMB": @368, @"downloadMB": @383, @"fit": @"optimal"},
        @"KittenML/kitten-tts-2": @{@"ttfaMs": @460, @"ramMB": (ramGB <= 16 ? @1055 : @1110), @"downloadMB": @1840, @"fit": ternaryFit},
        kCustomCloneModelId: @{@"ttfaMs": @480, @"ramMB": (ramGB <= 16 ? @1055 : @1110), @"downloadMB": @1840, @"fit": ternaryFit},
    };
}

static NSString *configuredAppGitHubRepo(void) {
    NSString *ov = [[[NSUserDefaults standardUserDefaults] stringForKey:kAppGitHubRepoKey]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (ov.length > 0 && [ov containsString:@"/"]) return ov;
    return kDefaultAppGitHubRepo;
}

static NSString *bundledNanoDir(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *res = [[NSBundle mainBundle] pathForResource:@"models/nano" ofType:nil];
    if (res && [fm fileExistsAtPath:[res stringByAppendingPathComponent:@"config.json"]]) return res;
    NSString *dev = [projectHomeDir() stringByAppendingPathComponent:@"assets/models/nano"];
    if ([fm fileExistsAtPath:[dev stringByAppendingPathComponent:@"config.json"]]) return dev;
    return nil;
}

static NSString *backingRepoIdForModel(NSString *modelId) {
    return [modelId isEqualToString:kCustomCloneModelId] ? @"KittenML/kitten-tts-2" : modelId;
}

static NSString *hfCacheDirForRepo(NSString *repoId) {
    if (!repoId || [repoId hasPrefix:@"/"] || [repoId containsString:@".."]) return nil;
    NSArray<NSString *> *parts = [repoId componentsSeparatedByString:@"/"];
    if (parts.count != 2 || parts[0].length == 0 || parts[1].length == 0) return nil;
    return [NSHomeDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@".cache/huggingface/hub/models--%@--%@", parts[0], parts[1]]];
}

static NSArray<NSDictionary *> *builtInModels(void) {
    return @[
        @{
            @"id": @"KittenML/kitten-tts-2-nano",
            @"name": @"KittenML/kitten-tts-2-nano",
            @"short": @"Nano",
            @"subDE": @"In App · DE/EN · E-Cores",
            @"subEN": @"Bundled · DE/EN · E-Cores",
            @"downloadMB": @40,
            @"builtin": @YES,
            @"bundled": @YES
        },
        @{
            @"id": @"KittenML/kitten-tts-2-mini",
            @"name": @"KittenML/kitten-tts-2-mini",
            @"short": @"Mini",
            @"subDE": @"Kompakt · 16 Sprachen",
            @"subEN": @"Compact · 16 languages",
            @"downloadMB": @97,
            @"builtin": @YES,
            @"bundled": @NO
        },
        @{
            @"id": kSupertonic3ModelId,
            @"name": @"Supertone/supertonic-3",
            @"short": @"Supertonic 3",
            @"subDE": @"44,1 kHz · 31 Sprachen · CPU",
            @"subEN": @"44.1 kHz · 31 languages · CPU",
            @"downloadMB": @383,
            @"builtin": @YES,
            @"bundled": @NO
        },
        @{
            @"id": @"KittenML/kitten-tts-2",
            @"name": @"KittenML/kitten-tts-2 (Ternary)",
            @"short": @"Ternary",
            @"subDE": @"115 Stimmen · Apple MLX (GPU)",
            @"subEN": @"115 voices · Apple MLX (GPU)",
            @"downloadMB": @1840,
            @"builtin": @YES,
            @"bundled": @NO
        },
        @{
            @"id": kCustomCloneModelId,
            @"name": @"Custom (Voice Cloning)",
            @"short": @"Custom",
            @"subDE": @"Eigene Stimme (5-30 s) · Cloning",
            @"subEN": @"Own voice (5-30 s) · Cloning",
            @"downloadMB": @1840,
            @"builtin": @YES,
            @"bundled": @NO
        },
    ];
}

static unsigned long long directoryRegularFileBytes(NSString *dir) {
    if (!dir) return 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDirectoryEnumerator *en = [fm enumeratorAtPath:dir];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    unsigned long long bytes = 0;
    NSString *rel = nil;
    while ((rel = [en nextObject])) {
        NSString *resolved = [[dir stringByAppendingPathComponent:rel] stringByResolvingSymlinksInPath];
        if ([seen containsObject:resolved]) continue;
        [seen addObject:resolved];
        NSDictionary *attrs = [fm attributesOfItemAtPath:resolved error:nil];
        if ([attrs[NSFileType] isEqualToString:NSFileTypeRegular]) {
            bytes += [attrs[NSFileSize] unsignedLongLongValue];
        }
    }
    return bytes;
}

static BOOL isChatterboxS3GenCached(void) {
    NSString *snaps = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub/models--ResembleAI--chatterbox-turbo/snapshots"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *snap in [fm contentsOfDirectoryAtPath:snaps error:nil]) {
        NSString *f = [[snaps stringByAppendingPathComponent:snap] stringByAppendingPathComponent:@"s3gen_meanflow.safetensors"];
        if ([fm fileExistsAtPath:f]) return YES;
    }
    return NO;
}

static BOOL snapshotDirIsCompleteForRepo(NSString *dir, NSString *repo) {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL looksSupertonic = [repo isEqualToString:kSupertonic3ModelId]
        || [repo.lowercaseString hasPrefix:@"supertone/supertonic"]
        || [fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"onnx/vocoder.onnx"]];
    if (looksSupertonic) {
        NSArray<NSString *> *req = @[
            @"onnx/vocoder.onnx", @"onnx/vector_estimator.onnx",
            @"onnx/text_encoder.onnx", @"onnx/duration_predictor.onnx", @"onnx/tts.json"
        ];
        for (NSString *rel in req) {
            if (![fm fileExistsAtPath:[dir stringByAppendingPathComponent:rel]]) return NO;
        }
        return YES;
    }

    NSString *cfgPath = [dir stringByAppendingPathComponent:@"config.json"];
    if (![fm fileExistsAtPath:cfgPath]) return NO;

    NSData *cfgData = [NSData dataWithContentsOfFile:cfgPath];
    id cfgObj = cfgData ? [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil] : nil;
    if ([cfgObj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *cfg = (NSDictionary *)cfgObj;
        NSString *mtype = [cfg[@"type"] isKindOfClass:[NSString class]] ? [cfg[@"type"] uppercaseString] : @"";
        if ([mtype isEqualToString:@"KITTEN2_TINY"]) {
            NSString *vocab = [cfg[@"vocab"] isKindOfClass:[NSString class]] ? cfg[@"vocab"] : @"vocab.json";
            if (![fm fileExistsAtPath:[dir stringByAppendingPathComponent:vocab]]) return NO;
            NSDictionary *langs = [cfg[@"languages"] isKindOfClass:[NSDictionary class]] ? cfg[@"languages"] : nil;
            if (langs.count > 0) {
                for (id lkey in langs) {
                    NSDictionary *entry = [langs[lkey] isKindOfClass:[NSDictionary class]] ? langs[lkey] : nil;
                    NSString *mf = [entry[@"model_file"] isKindOfClass:[NSString class]] ? entry[@"model_file"] : nil;
                    NSString *vf = [entry[@"voices"] isKindOfClass:[NSString class]] ? entry[@"voices"] : nil;
                    if (mf.length > 0 && vf.length > 0
                        && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:mf]]
                        && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:vf]]) {
                        return YES;
                    }
                }
                return NO;
            }
        } else if ([mtype isEqualToString:@"KITTEN2"]) {
            NSString *lmDir = [cfg[@"lm_dir"] isKindOfClass:[NSString class]] ? cfg[@"lm_dir"] : @"lm";
            NSString *lmPacked = [cfg[@"lm_packed"] isKindOfClass:[NSString class]] ? cfg[@"lm_packed"] : [lmDir stringByAppendingPathComponent:@"model-ternary.safetensors"];
            BOOL hasLM = [fm fileExistsAtPath:[dir stringByAppendingPathComponent:lmPacked]];
            if (!hasLM) {
                for (NSString *f in [fm contentsOfDirectoryAtPath:[dir stringByAppendingPathComponent:lmDir] error:nil]) {
                    if ([f hasSuffix:@".safetensors"]) { hasLM = YES; break; }
                }
            }
            NSString *spk = [cfg[@"speaker_embedding"] isKindOfClass:[NSString class]] ? cfg[@"speaker_embedding"] : @"speaker/model.safetensors";
            NSString *voices = [cfg[@"voices"] isKindOfClass:[NSString class]] ? cfg[@"voices"] : @"voices/voices.json";
            return hasLM
                && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:spk]]
                && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:voices]]
                && isChatterboxS3GenCached();
        } else if ([mtype isEqualToString:@"ONNX1"] || [mtype isEqualToString:@"ONNX2"]) {
            NSString *mf = [cfg[@"model_file"] isKindOfClass:[NSString class]] ? cfg[@"model_file"] : nil;
            NSString *vf = [cfg[@"voices"] isKindOfClass:[NSString class]] ? cfg[@"voices"] : nil;
            if (mf.length > 0 && ![fm fileExistsAtPath:[dir stringByAppendingPathComponent:mf]]) return NO;
            if (vf.length > 0 && ![fm fileExistsAtPath:[dir stringByAppendingPathComponent:vf]]) return NO;
            return (mf.length > 0);
        }
    }

    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if ([f hasSuffix:@".onnx"] || [f hasSuffix:@".safetensors"] || [f isEqualToString:@"lm"]) return YES;
    }
    return NO;
}

static BOOL isSupertonicDir(NSString *dir) {
    if (dir.length == 0) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"onnx/vocoder.onnx"]]
        && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"onnx/tts.json"]];
}

static NSString *resolvedLocalModelDir(NSString *repo) {
    if (repo.length == 0) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([repo isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil) return bundledNanoDir();
    if ([repo hasPrefix:@"/"]) return snapshotDirIsCompleteForRepo(repo, repo) ? repo : nil;
    NSString *cacheDir = hfCacheDirForRepo(repo);
    if (!cacheDir) return nil;
    NSString *root = [cacheDir stringByAppendingPathComponent:@"snapshots"];
    for (NSString *snap in [fm contentsOfDirectoryAtPath:root error:nil]) {
        NSString *dir = [root stringByAppendingPathComponent:snap];
        if (snapshotDirIsCompleteForRepo(dir, repo)) return dir;
    }
    return nil;
}

static BOOL dirHasKitten2Config(NSString *dir) {
    if (dir.length == 0) return NO;
    NSData *cfgData = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"config.json"]];
    if (!cfgData) return NO;
    id cfgObj = [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil];
    if (![cfgObj isKindOfClass:[NSDictionary class]]) return NO;
    NSString *mtype = [cfgObj[@"type"] isKindOfClass:[NSString class]] ? [cfgObj[@"type"] uppercaseString] : @"";
    return [mtype isEqualToString:@"KITTEN2"];
}

static BOOL isKitten2Repo(NSString *repo) {
    if (repo.length == 0) return NO;
    if ([repo isEqualToString:@"KittenML/kitten-tts-2"] || [repo hasSuffix:@"/kitten-tts-2"]) return YES;
    NSString *dir = resolvedLocalModelDir(repo);
    if (dir && dirHasKitten2Config(dir)) return YES;
    if ([repo hasPrefix:@"/"]) return dirHasKitten2Config(repo);
    NSString *cacheDir = hfCacheDirForRepo(repo);
    if (cacheDir) {
        NSString *root = [cacheDir stringByAppendingPathComponent:@"snapshots"];
        for (NSString *snap in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:nil]) {
            if (dirHasKitten2Config([root stringByAppendingPathComponent:snap])) return YES;
        }
    }
    return NO;
}

static BOOL isOwnedHFCacheDirName(NSString *entry, NSArray<NSDictionary *> *customModels) {
    if (![entry hasPrefix:@"models--"]) return NO;
    if ([entry hasPrefix:@"models--KittenML--"] ||
        [entry hasPrefix:@"models--Supertone--"] ||
        [entry isEqualToString:@"models--ResembleAI--chatterbox-turbo"]) {
        return YES;
    }
    for (NSDictionary *m in (customModels ?: @[])) {
        NSString *mid = [m[@"id"] isKindOfClass:[NSString class]] ? m[@"id"] : @"";
        NSString *cdir = hfCacheDirForRepo(mid);
        if (cdir && [[cdir lastPathComponent] isEqualToString:entry]) return YES;
    }
    return NO;
}

// Safely deletes a single HF model repo folder, its .locks entry, and any shared hub/blobs/*
// files ONLY when no other model in ~/.cache/huggingface/hub (including third-party LLMs) references them.
static BOOL removeHFCacheRepoSafely(NSString *cacheDir, NSError **outErr) {
    if (cacheDir.length == 0) return YES;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *hubDir = [[NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub"] stringByStandardizingPath];
    NSString *stdTarget = [cacheDir stringByStandardizingPath];
    NSString *repoDirName = [stdTarget lastPathComponent];
    if (![[stdTarget stringByDeletingLastPathComponent] isEqualToString:hubDir] || ![repoDirName hasPrefix:@"models--"]) {
        return NO;
    }

    NSString *sharedBlobsPrefix = [[hubDir stringByAppendingPathComponent:@"blobs"] stringByAppendingString:@"/"];
    NSMutableSet<NSString *> *candidateSharedBlobs = [NSMutableSet set];
    NSString *repoBlobsDir = [stdTarget stringByAppendingPathComponent:@"blobs"];
    for (NSString *entry in [fm contentsOfDirectoryAtPath:repoBlobsDir error:nil]) {
        NSString *p = [repoBlobsDir stringByAppendingPathComponent:entry];
        NSDictionary *la = [fm attributesOfItemAtPath:p error:nil];
        if (![la[NSFileType] isEqualToString:NSFileTypeSymbolicLink]) continue;
        NSString *resolved = [[p stringByResolvingSymlinksInPath] stringByStandardizingPath];
        if ([resolved hasPrefix:sharedBlobsPrefix] && [fm fileExistsAtPath:resolved]) {
            [candidateSharedBlobs addObject:resolved];
        }
    }

    BOOL ok = YES;
    if ([fm fileExistsAtPath:stdTarget]) {
        ok = [fm removeItemAtPath:stdTarget error:outErr];
    }
    // Remove corresponding HF .locks/<repoDirName> directory if present.
    NSString *lockDir = [[hubDir stringByAppendingPathComponent:@".locks"] stringByAppendingPathComponent:repoDirName];
    if ([fm fileExistsAtPath:lockDir]) {
        [fm removeItemAtPath:lockDir error:nil];
    }

    if (ok && candidateSharedBlobs.count > 0) {
        NSMutableSet<NSString *> *usedByOthers = [NSMutableSet set];
        for (NSString *other in [fm contentsOfDirectoryAtPath:hubDir error:nil]) {
            if (![other hasPrefix:@"models--"] || [other isEqualToString:repoDirName]) continue;
            NSString *oBlobs = [[hubDir stringByAppendingPathComponent:other] stringByAppendingPathComponent:@"blobs"];
            for (NSString *b in [fm contentsOfDirectoryAtPath:oBlobs error:nil]) {
                NSString *bp = [oBlobs stringByAppendingPathComponent:b];
                NSDictionary *la = [fm attributesOfItemAtPath:bp error:nil];
                if (![la[NSFileType] isEqualToString:NSFileTypeSymbolicLink]) continue;
                NSString *res = [[bp stringByResolvingSymlinksInPath] stringByStandardizingPath];
                if ([res hasPrefix:sharedBlobsPrefix]) [usedByOthers addObject:res];
            }
        }
        for (NSString *blobPath in candidateSharedBlobs) {
            if ([usedByOthers containsObject:blobPath]) continue;
            [fm removeItemAtPath:blobPath error:nil];
            NSString *parent = [blobPath stringByDeletingLastPathComponent];
            if ([parent hasPrefix:sharedBlobsPrefix]) {
                NSArray *rem = [fm contentsOfDirectoryAtPath:parent error:nil];
                if (rem && rem.count == 0) [fm removeItemAtPath:parent error:nil];
            }
        }
    }
    return ok;
}

static void removeChatterboxCacheIfUnused(NSArray<NSDictionary *> *modelsSnapshot, NSString *excludingRepo) {
    for (NSDictionary *m in modelsSnapshot) {
        NSString *oid = m[@"id"];
        if ([oid isEqualToString:kCustomCloneModelId]) continue;
        NSString *orepo = backingRepoIdForModel(oid);
        if ([orepo isEqualToString:excludingRepo]) continue;
        if (resolvedLocalModelDir(orepo) != nil && isKitten2Repo(orepo)) return;
    }
    NSString *s3Dir = hfCacheDirForRepo(@"ResembleAI/chatterbox-turbo");
    if (s3Dir) removeHFCacheRepoSafely(s3Dir, nil);
}

static NSDictionary<NSString *, NSString *> *kitten2VoicePrefixToLang(void) {
    return @{
        @"german": @"de",
        @"french": @"fr",
        @"spanish": @"es",
        @"italian": @"it",
        @"portuguese": @"pt",
        @"dutch": @"nl",
        @"polish": @"pl",
        @"turkish": @"tr",
        @"russian": @"ru",
        @"arabic": @"ar",
        @"hindi": @"hi",
        @"indonesian": @"id",
        @"japanese": @"ja",
        @"korean": @"ko",
        @"chinese": @"zh",
    };
}

static NSString *kitten2VoicePrefixForLang(NSString *lang) {
    if (lang.length == 0) return nil;
    NSDictionary<NSString *, NSString *> *map = kitten2VoicePrefixToLang();
    for (NSString *prefix in map) {
        if ([map[prefix] isEqualToString:lang]) return prefix;
    }
    return nil;
}

static NSArray<NSString *> *supertonic3LanguageCodes(void) {
    return @[
        @"en", @"de", @"fr", @"es", @"it", @"pt", @"nl", @"pl", @"sv", @"da", @"fi",
        @"cs", @"sk", @"sl", @"hr", @"hu", @"ro", @"bg", @"el", @"tr", @"ru", @"uk",
        @"ar", @"hi", @"id", @"vi", @"ko", @"ja", @"et", @"lt", @"lv"
    ];
}

static NSArray<NSString *> *miniDefaultLanguageCodes(void) {
    return @[@"en", @"de", @"fr", @"es", @"it", @"pt", @"nl", @"da", @"fi", @"sv", @"tr", @"ru", @"hi", @"ko", @"sw"];
}

static NSArray<NSString *> *kitten2DefaultLanguageCodes(void) {
    return @[@"en", @"de", @"fr", @"es", @"it", @"pt", @"nl", @"pl", @"tr", @"ru", @"ar", @"hi", @"id", @"ja", @"ko", @"zh"];
}

static BOOL isTinyLangSupportedByRuntime(NSString *rawCode) {
    NSString *code = [rawCode lowercaseString];
    if (![code isEqualToString:@"ja"] && ![code isEqualToString:@"zh"]) return YES;
    NSString *pkg = [code isEqualToString:@"ja"] ? @"pyopenjtalk" : @"pypinyin";
    NSString *pyPath = venvPythonPath();
    if (pyPath.length == 0) return NO;
    NSString *venvRoot = [[pyPath stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
    NSString *libDir = [venvRoot stringByAppendingPathComponent:@"lib"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *sub in [fm contentsOfDirectoryAtPath:libDir error:nil]) {
        if (![sub hasPrefix:@"python"]) continue;
        NSString *sp = [[libDir stringByAppendingPathComponent:sub] stringByAppendingPathComponent:@"site-packages"];
        if ([fm fileExistsAtPath:[sp stringByAppendingPathComponent:pkg]] ||
            [fm fileExistsAtPath:[sp stringByAppendingPathComponent:[pkg stringByAppendingString:@".py"]]]) {
            return YES;
        }
    }
    return NO;
}

static NSString *clampedLanguageCode(NSString *curLang, NSArray<NSDictionary<NSString *, NSString *> *> *supportedLanguages) {
    BOOL langSupported = NO;
    BOOL supportsEn = NO;
    for (NSDictionary *le in supportedLanguages) {
        NSString *c = le[@"code"];
        if ([c isEqualToString:curLang]) langSupported = YES;
        if ([c isEqualToString:@"en"]) supportsEn = YES;
    }
    if (langSupported || supportedLanguages.count == 0) return curLang ?: @"en";
    return supportsEn ? @"en" : (supportedLanguages[0][@"code"] ?: @"en");
}

static NSDictionary<NSString *, NSString *> *languageEntryForCode(NSString *rawCode) {
    NSString *code = [[rawCode stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (code.length == 0) return nil;
    static NSLocale *enLoc = nil;
    static NSLocale *deLoc = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        enLoc = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        deLoc = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
    });
    NSString *enName = [enLoc localizedStringForLanguageCode:code];
    NSString *deName = [deLoc localizedStringForLanguageCode:code];
    if (enName.length == 0) {
        enName = [code uppercaseString];
    } else {
        enName = [enName stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                                                 withString:[[enName substringToIndex:1] uppercaseStringWithLocale:enLoc]];
    }
    if (deName.length == 0) {
        deName = enName;
    } else {
        deName = [deName stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                                                 withString:[[deName substringToIndex:1] uppercaseStringWithLocale:deLoc]];
    }
    return @{@"code": code, @"en": enName, @"de": deName};
}

static BOOL localTinyLangWeightsExist(NSString *dir, NSDictionary *langCfg) {
    if (dir.length == 0 || ![langCfg isKindOfClass:[NSDictionary class]]) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    NSString *mf = [langCfg[@"model_file"] isKindOfClass:[NSString class]] ? langCfg[@"model_file"] : nil;
    if (mf.length > 0) [candidates addObject:mf];
    NSDictionary *mfiles = [langCfg[@"model_files"] isKindOfClass:[NSDictionary class]] ? langCfg[@"model_files"] : nil;
    for (id v in mfiles.allValues) {
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) [candidates addObject:v];
    }
    if (candidates.count == 0) return YES;
    BOOL hasModel = NO;
    for (NSString *rel in candidates) {
        if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:rel]]) { hasModel = YES; break; }
    }
    if (!hasModel) return NO;
    NSString *vf = [langCfg[@"voices"] isKindOfClass:[NSString class]] ? langCfg[@"voices"] : nil;
    if (vf.length > 0 && ![fm fileExistsAtPath:[dir stringByAppendingPathComponent:vf]]) return NO;
    return YES;
}

static NSArray<NSDictionary<NSString *, NSString *> *> *languagesForModel(NSString *modelId) {
    NSString *repo = backingRepoIdForModel(modelId);
    NSString *localDir = resolvedLocalModelDir(repo);
    NSString *lowRepo = [repo lowercaseString] ?: @"";
    NSMutableOrderedSet<NSString *> *codes = [NSMutableOrderedSet orderedSet];

    if ([repo isEqualToString:kSupertonic3ModelId] || [lowRepo hasPrefix:@"supertone/supertonic"] || isSupertonicDir(localDir)) {
        [codes addObjectsFromArray:supertonic3LanguageCodes()];
    } else if (localDir.length > 0) {
        NSData *cfgData = [NSData dataWithContentsOfFile:[localDir stringByAppendingPathComponent:@"config.json"]];
        id cfgObj = cfgData ? [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil] : nil;
        NSDictionary *cfg = [cfgObj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)cfgObj : nil;
        NSString *mtype = [cfg[@"type"] isKindOfClass:[NSString class]] ? [cfg[@"type"] uppercaseString] : @"";

        if ([mtype isEqualToString:@"KITTEN2_TINY"] && [cfg[@"languages"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *langs = cfg[@"languages"];
            BOOL isBundledNano = ([repo isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil && [localDir isEqualToString:bundledNanoDir()]);
            BOOL isLocalFolder = [repo hasPrefix:@"/"];
            if (isBundledNano || isLocalFolder) {
                for (id k in langs) {
                    if (![k isKindOfClass:[NSString class]]) continue;
                    NSString *lc = [(NSString *)k lowercaseString];
                    if (isTinyLangSupportedByRuntime(lc) && localTinyLangWeightsExist(localDir, langs[k])) [codes addObject:lc];
                }
                // For Nano, also include any additional languages downloaded into HF cache snapshots.
                if (isBundledNano) {
                    NSString *hfCache = hfCacheDirForRepo(repo);
                    NSString *snapsRoot = hfCache ? [hfCache stringByAppendingPathComponent:@"snapshots"] : nil;
                    for (NSString *snap in (snapsRoot ? [[NSFileManager defaultManager] contentsOfDirectoryAtPath:snapsRoot error:nil] : @[])) {
                        NSString *hfSnap = [snapsRoot stringByAppendingPathComponent:snap];
                        NSData *hfData = [NSData dataWithContentsOfFile:[hfSnap stringByAppendingPathComponent:@"config.json"]];
                        id hfObj = hfData ? [NSJSONSerialization JSONObjectWithData:hfData options:0 error:nil] : nil;
                        NSDictionary *hfLangs = ([hfObj isKindOfClass:[NSDictionary class]] && [hfObj[@"languages"] isKindOfClass:[NSDictionary class]]) ? hfObj[@"languages"] : langs;
                        for (id k in hfLangs) {
                            if (![k isKindOfClass:[NSString class]]) continue;
                            NSString *lc = [(NSString *)k lowercaseString];
                            if (isTinyLangSupportedByRuntime(lc) && localTinyLangWeightsExist(hfSnap, hfLangs[k])) [codes addObject:lc];
                        }
                    }
                }
                if (codes.count == 0) {
                    for (id k in langs) {
                        if (![k isKindOfClass:[NSString class]]) continue;
                        NSString *lc = [(NSString *)k lowercaseString];
                        if (isTinyLangSupportedByRuntime(lc)) [codes addObject:lc];
                    }
                }
            } else {
                // HF KITTEN2_TINY model (e.g. Mini): expose all runtime-supported languages declared in config.json.
                for (id k in langs) {
                    if (![k isKindOfClass:[NSString class]]) continue;
                    NSString *lc = [(NSString *)k lowercaseString];
                    if (isTinyLangSupportedByRuntime(lc)) [codes addObject:lc];
                }
            }
        } else if ([mtype isEqualToString:@"KITTEN2"]) {
            [codes addObject:@"en"];
            NSString *vrel = [cfg[@"voices"] isKindOfClass:[NSString class]] ? cfg[@"voices"] : @"voices/voices.json";
            NSData *vdata = [NSData dataWithContentsOfFile:[localDir stringByAppendingPathComponent:vrel]];
            id vobj = vdata ? [NSJSONSerialization JSONObjectWithData:vdata options:0 error:nil] : nil;
            if ([vobj isKindOfClass:[NSDictionary class]] && [(NSDictionary *)vobj count] > 0) {
                NSDictionary<NSString *, NSString *> *pfxMap = kitten2VoicePrefixToLang();
                for (id vk in (NSDictionary *)vobj) {
                    if (![vk isKindOfClass:[NSString class]]) continue;
                    NSString *low = [(NSString *)vk lowercaseString];
                    for (NSString *pfx in pfxMap) {
                        if ([low hasPrefix:pfx]) { [codes addObject:pfxMap[pfx]]; break; }
                    }
                }
            }
            if (codes.count <= 1) [codes addObjectsFromArray:kitten2DefaultLanguageCodes()];
        } else if ([mtype isEqualToString:@"ONNX1"] || [mtype isEqualToString:@"ONNX2"]) {
            [codes addObject:@"en"];
        }
    }

    if (codes.count == 0) {
        if ([repo isEqualToString:@"KittenML/kitten-tts-2-mini"]) [codes addObjectsFromArray:miniDefaultLanguageCodes()];
        else if ([repo isEqualToString:@"KittenML/kitten-tts-2"]) [codes addObjectsFromArray:kitten2DefaultLanguageCodes()];
        else [codes addObjectsFromArray:@[@"en", @"de"]];
    }

    NSMutableArray<NSDictionary<NSString *, NSString *> *> *entries = [NSMutableArray arrayWithCapacity:codes.count];
    for (NSString *c in codes) {
        NSDictionary *entry = languageEntryForCode(c);
        if (entry) [entries addObject:entry];
    }
    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSString *ca = a[@"code"], *cb = b[@"code"];
        if ([ca isEqualToString:@"en"] && ![cb isEqualToString:@"en"]) return NSOrderedAscending;
        if ([cb isEqualToString:@"en"] && ![ca isEqualToString:@"en"]) return NSOrderedDescending;
        if ([ca isEqualToString:@"de"] && ![cb isEqualToString:@"de"]) return NSOrderedAscending;
        if ([cb isEqualToString:@"de"] && ![ca isEqualToString:@"de"]) return NSOrderedDescending;
        return [a[@"en"] localizedStandardCompare:b[@"en"]];
    }];
    return entries;
}

static NSArray<NSString *> *voicesFromLocalModelDir(NSString *dir, NSString *lang) {
    if (dir.length == 0) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (isSupertonicDir(dir)) {
        NSString *stylesDir = [dir stringByAppendingPathComponent:@"voice_styles"];
        NSMutableArray<NSString *> *found = [NSMutableArray array];
        for (NSString *f in [fm contentsOfDirectoryAtPath:stylesDir error:nil]) {
            if ([f.lowercaseString hasSuffix:@".json"]) {
                [found addObject:[f stringByDeletingPathExtension]];
            }
        }
        if (found.count > 0) {
            [found sortUsingSelector:@selector(localizedStandardCompare:)];
            return found;
        }
        return @[@"M1", @"M2", @"M3", @"M4", @"M5", @"F1", @"F2", @"F3", @"F4", @"F5"];
    }

    NSData *cfgData = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"config.json"]];
    id cfgObj = cfgData ? [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil] : nil;
    if (![cfgObj isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *cfg = (NSDictionary *)cfgObj;
    NSString *mtype = [cfg[@"type"] isKindOfClass:[NSString class]] ? [cfg[@"type"] uppercaseString] : @"";

    if ([mtype isEqualToString:@"KITTEN2_TINY"] && [cfg[@"voices"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *vmap = cfg[@"voices"];
        NSArray *arr = [vmap[lang] isKindOfClass:[NSArray class]] ? vmap[lang] : nil;
        if (!arr.count) {
            NSString *dlang = [cfg[@"default_language"] isKindOfClass:[NSString class]] ? cfg[@"default_language"] : @"en";
            arr = [vmap[dlang] isKindOfClass:[NSArray class]] ? vmap[dlang] : nil;
        }
        if (!arr.count && vmap.count > 0) {
            id firstVal = vmap[vmap.allKeys.firstObject];
            if ([firstVal isKindOfClass:[NSArray class]]) arr = firstVal;
        }
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (id item in arr) {
            if ([item isKindOfClass:[NSDictionary class]] && [item[@"name"] isKindOfClass:[NSString class]]) {
                [names addObject:item[@"name"]];
            } else if ([item isKindOfClass:[NSString class]]) {
                [names addObject:item];
            }
        }
        return names.count > 0 ? names : nil;
    }

    if ([mtype isEqualToString:@"KITTEN2"]) {
        NSString *vrel = [cfg[@"voices"] isKindOfClass:[NSString class]] ? cfg[@"voices"] : @"voices/voices.json";
        NSData *vdata = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:vrel]];
        id vobj = vdata ? [NSJSONSerialization JSONObjectWithData:vdata options:0 error:nil] : nil;
        if ([vobj isKindOfClass:[NSDictionary class]] && [(NSDictionary *)vobj count] > 0) {
            NSMutableArray<NSString *> *keys = [[(NSDictionary *)vobj allKeys] mutableCopy];
            [keys sortUsingSelector:@selector(localizedStandardCompare:)];
            NSString *langPrefix = kitten2VoicePrefixForLang(lang);
            if (langPrefix.length > 0) {
                NSMutableArray<NSString *> *langFirst = [NSMutableArray array];
                NSMutableArray<NSString *> *rest = [NSMutableArray array];
                for (NSString *k in keys) {
                    if ([k.lowercaseString hasPrefix:langPrefix]) [langFirst addObject:k];
                    else [rest addObject:k];
                }
                if (langFirst.count > 0) {
                    [langFirst addObjectsFromArray:rest];
                    return langFirst;
                }
            }
            return keys;
        }
    }

    if (([mtype isEqualToString:@"ONNX1"] || [mtype isEqualToString:@"ONNX2"])
        && [cfg[@"voice_aliases"] isKindOfClass:[NSDictionary class]]
        && [(NSDictionary *)cfg[@"voice_aliases"] count] > 0) {
        return [[(NSDictionary *)cfg[@"voice_aliases"] allKeys] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    }
    return nil;
}

static BOOL isSupertonicRepo(NSString *repo, NSString *localDir) {
    NSString *low = [[repo ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if ([low hasPrefix:@"supertone/supertonic"]) return YES;
    return isSupertonicDir(localDir);
}

static NSString *formatKHzLabel(double sr, BOOL german) {
    if (sr <= 0.0) sr = 24000.0;
    double khz = sr / 1000.0;
    if (fabs(khz - round(khz)) < 0.05) {
        return [NSString stringWithFormat:@"%.0f kHz", round(khz)];
    }
    NSString *s = [NSString stringWithFormat:@"%.1f kHz", khz];
    return german ? [s stringByReplacingOccurrencesOfString:@"." withString:@","] : s;
}

static unsigned long long resolvedFileSizeBytes(NSString *path) {
    if (path.length == 0) return 0;
    NSString *real = [path stringByResolvingSymlinksInPath];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:real error:nil];
    return [attrs fileSize];
}

static NSString *formatMBShort(unsigned long long bytes) {
    if (bytes == 0) return @"";
    double mb = (double)bytes / 1000000.0;
    if (mb < 1.0) return @"<1 MB";
    return [NSString stringWithFormat:@"%.0f MB", round(mb)];
}

static NSString *detectQuantTag(NSString *hint) {
    NSString *low = [hint lowercaseString] ?: @"";
    if ([low containsString:@"int4"] || [low containsString:@"q4"]) return @"INT4";
    if ([low containsString:@"int8"] || [low containsString:@"q8"]) return @"INT8";
    if ([low containsString:@"bf16"]) return @"BF16";
    if ([low containsString:@"fp16"] || [low containsString:@"f16"]) return @"FP16";
    if ([low containsString:@"fp32"] || [low containsString:@"f32"]) return @"FP32";
    return nil;
}

static NSDictionary *qualityProfileForModel(NSString *modelId, NSString *speechLang) {
    NSString *repo = backingRepoIdForModel(modelId);
    NSString *localDir = resolvedLocalModelDir(repo);
    NSFileManager *fm = [NSFileManager defaultManager];

    if (isSupertonicRepo(repo, localDir)) {
        double sr = 44100.0;
        if (localDir.length > 0) {
            NSData *ttsData = [NSData dataWithContentsOfFile:[localDir stringByAppendingPathComponent:@"onnx/tts.json"]];
            id ttsObj = ttsData ? [NSJSONSerialization JSONObjectWithData:ttsData options:0 error:nil] : nil;
            if ([ttsObj isKindOfClass:[NSDictionary class]] && [ttsObj[@"ae"] isKindOfClass:[NSDictionary class]]) {
                double cfgSr = [ttsObj[@"ae"][@"sample_rate"] doubleValue];
                if (cfgSr >= 8000.0) sr = cfgSr;
            }
        }
        NSString *khzDE = formatKHzLabel(sr, YES);
        NSString *khzEN = formatKHzLabel(sr, NO);
        return @{
            @"default": @"standard",
            @"hintDE": [NSString stringWithFormat:@"%@ FP32 · Flow-Steps (mehr = feiner, langsamer).", khzDE],
            @"hintEN": [NSString stringWithFormat:@"%@ FP32 · Flow steps (higher = finer, slower).", khzEN],
            @"options": @[
                @{@"id": @"fast",     @"labelDE": @"5 Steps",  @"labelEN": @"5 Steps",  @"detailDE": @"FP32 · 5 Flow-Steps (schnell)",  @"detailEN": @"FP32 · 5 flow steps (fast)"},
                @{@"id": @"standard", @"labelDE": @"6 Steps",  @"labelEN": @"6 Steps",  @"detailDE": @"FP32 · 6 Flow-Steps (Standard)", @"detailEN": @"FP32 · 6 flow steps (default)"},
                @{@"id": @"high",     @"labelDE": @"10 Steps", @"labelEN": @"10 Steps", @"detailDE": @"FP32 · 10 Flow-Steps (fein)",    @"detailEN": @"FP32 · 10 flow steps (fine)"}
            ]
        };
    }

    NSDictionary *cfg = nil;
    double cfgSr = 24000.0;
    if (localDir.length > 0) {
        NSData *cfgData = [NSData dataWithContentsOfFile:[localDir stringByAppendingPathComponent:@"config.json"]];
        id cfgObj = cfgData ? [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil] : nil;
        if ([cfgObj isKindOfClass:[NSDictionary class]]) {
            cfg = (NSDictionary *)cfgObj;
            double srVal = [cfg[@"sample_rate"] doubleValue];
            if (srVal >= 8000.0) cfgSr = srVal;
        }
    }
    NSString *khzDE = formatKHzLabel(cfgSr, YES);
    NSString *khzEN = formatKHzLabel(cfgSr, NO);

    if (isKitten2Repo(repo)) {
        BOOL tightRam = (NSProcessInfo.processInfo.physicalMemory <= 17ULL * 1024ULL * 1024ULL * 1024ULL);
        return @{
            @"default": tightRam ? @"compact" : @"standard",
            @"hintDE": [NSString stringWithFormat:@"%@ MLX · Vocoder-Präzision (höher = mehr RAM).", khzDE],
            @"hintEN": [NSString stringWithFormat:@"%@ MLX · Vocoder precision (higher = more RAM).", khzEN],
            @"options": @[
                @{@"id": @"compact",  @"labelDE": @"BF16/FP16", @"labelEN": @"BF16/FP16", @"detailDE": @"Flow BF16 · HiFi-GAN FP16 (~980 MB)", @"detailEN": @"Flow BF16 · HiFi-GAN FP16 (~980 MB)"},
                @{@"id": @"standard", @"labelDE": @"BF16/FP32", @"labelEN": @"BF16/FP32", @"detailDE": @"Flow BF16 · HiFi-GAN FP32 (~1,0 GB)", @"detailEN": @"Flow BF16 · HiFi-GAN FP32 (~1.0 GB)"},
                @{@"id": @"high",     @"labelDE": @"FP32",      @"labelEN": @"FP32",      @"detailDE": @"Flow + HiFi-GAN FP32 (~1,25 GB)",     @"detailEN": @"Flow + HiFi-GAN FP32 (~1.25 GB)"}
            ]
        };
    }

    // KITTEN2_TINY, ONNX1/ONNX2 & custom ONNX models: inspect config.json + real local ONNX files & sizes.
    NSString *int4Path = nil;
    NSString *int8Path = nil;
    NSString *singlePath = nil;
    if (localDir.length > 0 && cfg != nil) {
        NSDictionary *entry = nil;
        NSDictionary *langs = [cfg[@"languages"] isKindOfClass:[NSDictionary class]] ? cfg[@"languages"] : nil;
        if (langs.count > 0) {
            NSString *reqLang = speechLang.length > 0 ? speechLang : @"en";
            entry = [langs[reqLang] isKindOfClass:[NSDictionary class]] ? langs[reqLang]
                : ([langs[@"de"] isKindOfClass:[NSDictionary class]] ? langs[@"de"]
                   : ([langs[@"en"] isKindOfClass:[NSDictionary class]] ? langs[@"en"] : nil));
            if (!entry) {
                id firstVal = langs[langs.allKeys.firstObject];
                if ([firstVal isKindOfClass:[NSDictionary class]]) entry = firstVal;
            }
        }
        NSDictionary *mfiles = [entry[@"model_files"] isKindOfClass:[NSDictionary class]] ? entry[@"model_files"]
            : ([cfg[@"model_files"] isKindOfClass:[NSDictionary class]] ? cfg[@"model_files"] : nil);
        NSString *f4 = [mfiles[@"int4"] isKindOfClass:[NSString class]] ? mfiles[@"int4"] : nil;
        NSString *f8 = [mfiles[@"int8"] isKindOfClass:[NSString class]] ? mfiles[@"int8"] : nil;
        if (f4.length > 0) {
            NSString *p4 = [localDir stringByAppendingPathComponent:f4];
            if ([fm fileExistsAtPath:p4]) int4Path = p4;
        }
        if (f8.length > 0) {
            NSString *p8 = [localDir stringByAppendingPathComponent:f8];
            if ([fm fileExistsAtPath:p8]) int8Path = p8;
        }
        NSString *mf = [entry[@"model_file"] isKindOfClass:[NSString class]] ? entry[@"model_file"]
            : ([cfg[@"model_file"] isKindOfClass:[NSString class]] ? cfg[@"model_file"] : nil);
        if (mf.length > 0) {
            NSString *pm = [localDir stringByAppendingPathComponent:mf];
            if ([fm fileExistsAtPath:pm]) {
                singlePath = pm;
                if (!int8Path && (!int4Path || ![pm isEqualToString:int4Path])) {
                    NSString *tag = detectQuantTag([NSString stringWithFormat:@"%@ %@ %@", mf, cfg[@"model"] ?: @"", repo ?: @""]);
                    if ([tag isEqualToString:@"INT4"]) {
                        if (!int4Path) int4Path = pm;
                    } else if (entry != nil || [tag isEqualToString:@"INT8"]) {
                        int8Path = pm;
                    }
                }
            }
        }
    }

    if (int4Path.length > 0 && int8Path.length > 0) {
        NSString *sz4 = formatMBShort(resolvedFileSizeBytes(int4Path));
        NSString *sz8 = formatMBShort(resolvedFileSizeBytes(int8Path));
        NSString *s4 = sz4.length > 0 ? [NSString stringWithFormat:@" (%@)", sz4] : @"";
        NSString *s8DE = sz8.length > 0 ? [NSString stringWithFormat:@" (%@, Standard)", sz8] : @" (Standard)";
        NSString *s8EN = sz8.length > 0 ? [NSString stringWithFormat:@" (%@, default)", sz8] : @" (default)";
        NSString *d4 = sz4.length > 0 ? [NSString stringWithFormat:@"INT4 · %@ ONNX", sz4] : @"INT4 · ONNX";
        NSString *d8 = sz8.length > 0 ? [NSString stringWithFormat:@"INT8 · %@ ONNX", sz8] : @"INT8 · ONNX";
        return @{
            @"default": @"int8",
            @"hintDE": [NSString stringWithFormat:@"%@ ONNX · INT4%@ oder INT8%@.", khzDE, s4, s8DE],
            @"hintEN": [NSString stringWithFormat:@"%@ ONNX · INT4%@ or INT8%@.", khzEN, s4, s8EN],
            @"options": @[
                @{@"id": @"int4", @"labelDE": @"INT4", @"labelEN": @"INT4", @"detailDE": d4, @"detailEN": d4},
                @{@"id": @"int8", @"labelDE": @"INT8", @"labelEN": @"INT8", @"detailDE": d8, @"detailEN": d8}
            ]
        };
    }
    if (int4Path.length > 0) {
        NSString *sz4 = formatMBShort(resolvedFileSizeBytes(int4Path));
        NSString *s4 = sz4.length > 0 ? [NSString stringWithFormat:@" (%@)", sz4] : @"";
        NSString *d4 = sz4.length > 0 ? [NSString stringWithFormat:@"%@ ONNX · INT4 (%@)", khzDE, sz4] : [NSString stringWithFormat:@"%@ ONNX · INT4", khzDE];
        NSString *d4EN = sz4.length > 0 ? [NSString stringWithFormat:@"%@ ONNX · INT4 (%@)", khzEN, sz4] : [NSString stringWithFormat:@"%@ ONNX · INT4", khzEN];
        return @{
            @"default": @"int4",
            @"hintDE": [NSString stringWithFormat:@"%@ ONNX · lokal nur INT4%@.", khzDE, s4],
            @"hintEN": [NSString stringWithFormat:@"%@ ONNX · INT4%@ only locally.", khzEN, s4],
            @"options": @[
                @{@"id": @"int4", @"labelDE": @"INT4", @"labelEN": @"INT4", @"detailDE": d4, @"detailEN": d4EN}
            ]
        };
    }
    if (int8Path.length > 0 || [repo isEqualToString:@"KittenML/kitten-tts-2-nano"] || [repo isEqualToString:@"KittenML/kitten-tts-2-mini"]) {
        NSString *sz8 = formatMBShort(resolvedFileSizeBytes(int8Path));
        NSString *s8 = sz8.length > 0 ? [NSString stringWithFormat:@" (%@)", sz8] : @"";
        NSString *d8DE = sz8.length > 0 ? [NSString stringWithFormat:@"%@ ONNX · INT8 (%@)", khzDE, sz8] : [NSString stringWithFormat:@"%@ ONNX · INT8", khzDE];
        NSString *d8EN = sz8.length > 0 ? [NSString stringWithFormat:@"%@ ONNX · INT8 (%@)", khzEN, sz8] : [NSString stringWithFormat:@"%@ ONNX · INT8", khzEN];
        return @{
            @"default": @"int8",
            @"hintDE": [NSString stringWithFormat:@"%@ ONNX · lokal nur INT8%@.", khzDE, s8],
            @"hintEN": [NSString stringWithFormat:@"%@ ONNX · INT8%@ only locally.", khzEN, s8],
            @"options": @[
                @{@"id": @"int8", @"labelDE": @"INT8", @"labelEN": @"INT8", @"detailDE": d8DE, @"detailEN": d8EN}
            ]
        };
    }
    NSString *tag = detectQuantTag([NSString stringWithFormat:@"%@ %@ %@", singlePath.lastPathComponent ?: @"", cfg[@"model"] ?: @"", repo ?: @""]);
    NSString *lbl = tag ?: (singlePath.length > 0 ? @"ONNX" : @"Standard");
    NSString *sz = formatMBShort(resolvedFileSizeBytes(singlePath));
    NSString *szSuffix = sz.length > 0 ? [NSString stringWithFormat:@" (%@)", sz] : @"";
    NSString *hDE = singlePath.length > 0
        ? [NSString stringWithFormat:@"%@ ONNX · lokal nur %@%@.", khzDE, lbl, szSuffix]
        : @"Feste Modell-Qualität.";
    NSString *hEN = singlePath.length > 0
        ? [NSString stringWithFormat:@"%@ ONNX · %@%@ only locally.", khzEN, lbl, szSuffix]
        : @"Fixed model quality.";
    return @{
        @"default": @"standard",
        @"hintDE": hDE,
        @"hintEN": hEN,
        @"options": @[
            @{@"id": @"standard", @"labelDE": lbl, @"labelEN": lbl, @"detailDE": hDE, @"detailEN": hEN}
        ]
    };
}

static BOOL isModelCachedLocally(NSString *modelId) {
    NSString *repo = backingRepoIdForModel(modelId);
    return resolvedLocalModelDir(repo) != nil;
}

static unsigned long long totalDownloadedCacheBytes(NSArray<NSDictionary *> *customModels) {
    NSString *hubDir = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub"];
    NSFileManager *fm = [NSFileManager defaultManager];
    unsigned long long total = 0;
    for (NSString *entry in [fm contentsOfDirectoryAtPath:hubDir error:nil]) {
        if (!isOwnedHFCacheDirName(entry, customModels)) continue;
        NSString *snapDir = [[hubDir stringByAppendingPathComponent:entry] stringByAppendingPathComponent:@"snapshots"];
        total += directoryRegularFileBytes(snapDir);
    }
    return total;
}

static NSArray<NSURL *> *ownedHFCacheURLs(NSArray<NSDictionary *> *customModels) {
    NSString *hubDir = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    NSArray<NSString *> *entries = [[fm contentsOfDirectoryAtPath:hubDir error:nil] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSString *entry in entries) {
        if (!isOwnedHFCacheDirName(entry, customModels)) continue;
        [urls addObject:[NSURL fileURLWithPath:[hubDir stringByAppendingPathComponent:entry]]];
    }
    return urls;
}

static NSString *formatBytesCompact(unsigned long long bytes) {
    if (bytes == 0) return @"";
    double mb = (double)bytes / (1024.0 * 1024.0);
    return (mb >= 1000.0) ? [NSString stringWithFormat:@"%.1f GB", mb / 1024.0]
                          : [NSString stringWithFormat:@"%.0f MB", mb];
}

static NSString *cachedSizeLabelForModel(NSString *modelId) {
    NSString *repo = backingRepoIdForModel(modelId);
    unsigned long long bytes = 0;
    if ([repo isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil) {
        bytes = directoryRegularFileBytes(bundledNanoDir());
    } else if ([repo hasPrefix:@"/"]) {
        bytes = directoryRegularFileBytes(repo);
    } else {
        NSString *cacheDir = hfCacheDirForRepo(repo);
        if (!cacheDir) return nil;
        bytes = directoryRegularFileBytes([cacheDir stringByAppendingPathComponent:@"snapshots"]);
    }
    if (bytes == 0) return nil;
    double mb = (double)bytes / (1024.0 * 1024.0);
    return (mb >= 1000.0) ? [NSString stringWithFormat:@"%.1f GB", mb / 1024.0]
                          : [NSString stringWithFormat:@"%.0f MB", mb];
}

static NSArray<NSString *> *voicesForModelAndLang(NSString *modelId, NSString *lang) {
    NSString *repo = backingRepoIdForModel(modelId);
    if ([repo isEqualToString:kSupertonic3ModelId] || [repo.lowercaseString hasPrefix:@"supertone/supertonic"]) {
        NSString *localDir = resolvedLocalModelDir(repo);
        NSArray<NSString *> *dynamicVoices = localDir ? voicesFromLocalModelDir(localDir, lang) : nil;
        return (dynamicVoices.count > 0) ? dynamicVoices : @[@"M1", @"M2", @"M3", @"M4", @"M5", @"F1", @"F2", @"F3", @"F4", @"F5"];
    }
    if ([repo isEqualToString:@"KittenML/kitten-tts-2"]) {
        NSString *localDir = resolvedLocalModelDir(repo);
        NSString *langPrefix = kitten2VoicePrefixForLang(lang);
        if (localDir && langPrefix.length > 0) {
            NSArray<NSString *> *allV = voicesFromLocalModelDir(localDir, lang);
            NSMutableArray<NSString *> *curated = [NSMutableArray array];
            for (NSString *v in allV) {
                if ([v.lowercaseString hasPrefix:langPrefix]) [curated addObject:v];
            }
            for (NSString *base in @[@"Bruno", @"Bella", @"Claire", @"Eleanor", @"Alfred", @"Edith", @"AudiobookNarratorFemale"]) {
                if (![curated containsObject:base]) [curated addObject:base];
            }
            if (curated.count > 0) return curated;
        }
        return [lang isEqualToString:@"de"]
            ? @[@"German", @"GermanProfessor", @"GermanKneipe", @"Bruno", @"Bella", @"Claire", @"Eleanor", @"AudiobookNarratorFemale"]
            : @[@"Bruno", @"Bella", @"Claire", @"Eleanor", @"Alfred", @"Edith", @"AudiobookNarratorFemale", @"German"];
    }
    NSString *localDir = resolvedLocalModelDir(repo);
    if (localDir) {
        NSArray<NSString *> *dynamicVoices = voicesFromLocalModelDir(localDir, lang);
        if (dynamicVoices.count > 0) return dynamicVoices;
    }
    if ([repo isEqualToString:@"KittenML/kitten-tts-2-mini"]) {
        if ([lang isEqualToString:@"de"]) return @[@"Lena", @"Greta", @"Jonas", @"Felix", @"Eleanor", @"Martha", @"Serena", @"Vincent"];
        if ([lang isEqualToString:@"fr"]) return @[@"Camille", @"Chloe", @"Manon", @"Louis", @"Antoine", @"Julien", @"Mathis", @"Etienne"];
        if ([lang isEqualToString:@"es"]) return @[@"Lucia", @"Carmen", @"Javier", @"Diego", @"Eleanor", @"Martha", @"Serena", @"Vincent"];
        if ([lang isEqualToString:@"it"]) return @[@"Giulia", @"Chiara", @"Marco", @"Luca", @"Eleanor", @"Martha", @"Serena", @"Vincent"];
        if ([lang isEqualToString:@"pt"]) return @[@"Beatriz", @"Camila", @"Rafael", @"Thiago", @"Eleanor", @"Martha", @"Serena", @"Vincent"];
        return @[@"Eleanor", @"Martha", @"Serena", @"Iris", @"Grace", @"Edith", @"Otis", @"Vincent", @"Max", @"Danny"];
    }
    if ([lang isEqualToString:@"de"]) return @[@"Paul", @"Anna", @"Mia", @"Lukas"];
    if ([lang isEqualToString:@"en"]) return @[@"Eleanor", @"Martha", @"Serena", @"Iris", @"Grace", @"Edith", @"Otis", @"Vincent", @"Max", @"Danny"];
    if ([lang isEqualToString:@"fr"]) return @[@"Juliette", @"Gabriel", @"Nicolas"];
    if ([lang isEqualToString:@"es"]) return @[@"Sofia", @"Elena", @"Pablo", @"Mateo"];
    if ([lang isEqualToString:@"it"]) return @[@"Francesca", @"Alessandro", @"Giorgio", @"Davide"];
    if ([lang isEqualToString:@"pt"]) return @[@"Juliana", @"Larissa", @"Gustavo", @"Caio"];
    return @[@"Eleanor", @"Paul", @"Anna", @"Max"];
}

static BOOL confirmModelLicenseIfNeeded(NSString *modelId) {
    NSString *repo = backingRepoIdForModel(modelId);
    if (![repo isEqualToString:kSupertonic3ModelId]) return YES;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d boolForKey:kSupertonic3LicenseKey] || isModelCachedLocally(modelId)) return YES;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleInformational;
    alert.messageText = @"Supertone Supertonic 3 (OpenRAIL-M)";
    alert.informativeText = L(
        @"Supertonic 3 lädt ~380 MB ONNX-Modelldateien (31 Sprachen, 44,1 kHz, gepinnter Commit 724fb5ab) von HuggingFace herunter.\n\nLizenz: Code MIT · Modellgewichte OpenRAIL-M (Supertone Inc.). Möchtest du die OpenRAIL-M-Lizenzbedingungen akzeptieren und fortfahren?",
        @"Supertonic 3 downloads ~380 MB of ONNX model files (31 languages, 44.1 kHz, pinned commit 724fb5ab) from HuggingFace.\n\nLicense: Code MIT · Model weights OpenRAIL-M (Supertone Inc.). Do you want to accept the OpenRAIL-M terms and continue?"
    );
    [alert addButtonWithTitle:L(@"Akzeptieren & Fortfahren", @"Accept & Continue")];
    [alert addButtonWithTitle:L(@"Abbrechen", @"Cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return NO;
    [d setBool:YES forKey:kSupertonic3LicenseKey];
    return YES;
}

static NSComparisonResult compareSemver(NSString *a, NSString *b) {
    NSArray<NSString *> *pa = [a componentsSeparatedByString:@"."];
    NSArray<NSString *> *pb = [b componentsSeparatedByString:@"."];
    NSUInteger n = MAX(pa.count, pb.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSInteger va = (i < pa.count) ? [pa[i] integerValue] : 0;
        NSInteger vb = (i < pb.count) ? [pb[i] integerValue] : 0;
        if (va < vb) return NSOrderedAscending;
        if (va > vb) return NSOrderedDescending;
    }
    return NSOrderedSame;
}

static BOOL isStableSemver(NSString *v) {
    if (v.length == 0) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
    return ([v rangeOfCharacterFromSet:[allowed invertedSet]].location == NSNotFound);
}

static BOOL isValidReleaseVersion(NSString *v, BOOL allowPrerelease) {
    if (v.length == 0) return NO;
    NSRange dash = [v rangeOfString:@"-"];
    if (dash.location == NSNotFound) return isStableSemver(v);
    if (!allowPrerelease) return NO;
    NSString *core = [v substringToIndex:dash.location];
    NSString *pre = [v substringFromIndex:dash.location + 1];
    return (isStableSemver(core) && pre.length > 0);
}

static NSComparisonResult compareReleaseVersions(NSString *a, NSString *b) {
    NSRange da = [a rangeOfString:@"-"];
    NSRange db = [b rangeOfString:@"-"];
    NSString *ca = (da.location == NSNotFound) ? a : [a substringToIndex:da.location];
    NSString *cb = (db.location == NSNotFound) ? b : [b substringToIndex:db.location];
    NSComparisonResult coreCmp = compareSemver(ca, cb);
    if (coreCmp != NSOrderedSame) return coreCmp;
    BOOL hasPreA = (da.location != NSNotFound);
    BOOL hasPreB = (db.location != NSNotFound);
    if (!hasPreA && !hasPreB) return NSOrderedSame;
    if (!hasPreA && hasPreB) return NSOrderedDescending; // 0.0.12 > 0.0.12-beta.1
    if (hasPreA && !hasPreB) return NSOrderedAscending;  // 0.0.12-beta.1 < 0.0.12
    NSString *pa = [a substringFromIndex:da.location + 1];
    NSString *pb = [b substringFromIndex:db.location + 1];
    return [pa compare:pb options:NSNumericSearch | NSCaseInsensitiveSearch];
}

static NSDictionary *pickLatestGitHubRelease(id payload, NSString *currentVersion, NSString **outVersion) {
    NSArray *releases = nil;
    if ([payload isKindOfClass:[NSArray class]]) {
        releases = (NSArray *)payload;
    } else if ([payload isKindOfClass:[NSDictionary class]]) {
        releases = @[payload];
    } else {
        return nil;
    }
    BOOL allowPrerelease = ([currentVersion hasPrefix:@"0."] || [currentVersion containsString:@"-"]);
    NSDictionary *bestRel = nil;
    NSString *bestVer = nil;
    for (id item in releases) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *rel = (NSDictionary *)item;
        if ([rel[@"draft"] boolValue]) continue;
        if (!allowPrerelease && [rel[@"prerelease"] boolValue]) continue;
        NSString *tag = [rel[@"tag_name"] isKindOfClass:[NSString class]] ? rel[@"tag_name"] : @"";
        tag = [tag stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([tag hasPrefix:@"v"] || [tag hasPrefix:@"V"]) tag = [tag substringFromIndex:1];
        if (!isValidReleaseVersion(tag, allowPrerelease)) continue;
        if (!bestVer || compareReleaseVersions(bestVer, tag) == NSOrderedAscending) {
            bestVer = tag;
            bestRel = rel;
        }
    }
    if (outVersion) *outVersion = bestVer;
    return bestRel;
}

static BOOL requiresPythonAllows312(NSString *spec) {
    if (![spec isKindOfClass:[NSString class]] || spec.length == 0) return YES;
    for (NSString *raw in [spec componentsSeparatedByString:@","]) {
        NSString *clause = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([clause hasPrefix:@">="]) {
            if (compareSemver(@"3.12", [clause substringFromIndex:2]) == NSOrderedAscending) return NO;
        } else if ([clause hasPrefix:@"<="]) {
            if (compareSemver(@"3.12", [clause substringFromIndex:2]) == NSOrderedDescending) return NO;
        } else if ([clause hasPrefix:@"<"]) {
            if (compareSemver(@"3.12", [clause substringFromIndex:1]) != NSOrderedAscending) return NO;
        } else if ([clause hasPrefix:@">"]) {
            if (compareSemver(@"3.12", [clause substringFromIndex:1]) != NSOrderedDescending) return NO;
        }
    }
    return YES;
}

static NSString *pickLatestCompatiblePyPIVersion(NSDictionary *json) {
    NSDictionary *releases = json[@"releases"];
    NSString *best = nil;
    if ([releases isKindOfClass:[NSDictionary class]]) {
        for (NSString *ver in releases) {
            if (!isStableSemver(ver)) continue;
            NSArray *files = releases[ver];
            if (![files isKindOfClass:[NSArray class]] || files.count == 0) continue;
            BOOL ok = NO;
            for (NSDictionary *f in files) {
                if ([f[@"yanked"] boolValue]) continue;
                if (requiresPythonAllows312(f[@"requires_python"])) { ok = YES; break; }
            }
            if (ok && (!best || compareSemver(best, ver) == NSOrderedAscending)) {
                best = ver;
            }
        }
    }
    if (best) return best;
    NSString *fallback = json[@"info"][@"version"];
    return ([fallback isKindOfClass:[NSString class]] && isStableSemver(fallback)) ? fallback : nil;
}

static NSString *conciseFirstErrorLine(NSString *raw) {
    if (raw.length == 0) return @"";
    NSArray<NSString *> *lines = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSString *picked = nil;
    for (NSString *line in [lines reverseObjectEnumerator]) {
        NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length > 0) { picked = t; break; }
    }
    if (!picked) return @"";
    return (picked.length > 140) ? [[picked substringToIndex:140] stringByAppendingString:@"…"] : picked;
}

// MARK: - Weak WKScriptMessageHandler Proxy (Prevents Retain Cycles / Memory Leaks!)

@interface WeakScriptProxy : NSObject <WKScriptMessageHandler>
@property (weak) id<WKScriptMessageHandler> target;
- (instancetype)initWithTarget:(id<WKScriptMessageHandler>)target;
@end

@implementation WeakScriptProxy
- (instancetype)initWithTarget:(id<WKScriptMessageHandler>)target {
    self = [super init];
    if (self) _target = target;
    return self;
}
- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    [_target userContentController:ucc didReceiveScriptMessage:message];
}
@end

// MARK: - Pasteboard Payload Extractor (Files, URLs, HTML, Text) & Native Drag/Drop WKWebView Subclass

static BOOL isSingleHttpURLString(NSString *s) {
    if (s.length < 10 || s.length > 2048) return NO;
    if ([s rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) return NO;
    NSString *low = s.lowercaseString;
    if (![low hasPrefix:@"http://"] && ![low hasPrefix:@"https://"]) return NO;
    NSURL *u = [NSURL URLWithString:s];
    return (u != nil && u.host.length > 0);
}

static NSDictionary *extractPayloadFromPasteboard(NSPasteboard *pb) {
    if (!pb) return nil;
    // 1) Supported document file drops (PDF, EPUB, MD, TXT, RTF)
    NSArray<NSURL *> *fileUrls = [pb readObjectsForClasses:@[[NSURL class]]
                                                   options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    NSURL *fu = fileUrls.firstObject;
    if (fu && fu.isFileURL) {
        NSString *ext = fu.pathExtension.lowercaseString;
        NSSet<NSString *> *docExts = [NSSet setWithObjects:@"pdf", @"epub", @"md", @"markdown", @"txt", @"text", @"rtf", nil];
        if ([docExts containsObject:ext] && [[NSFileManager defaultManager] fileExistsAtPath:fu.path]) {
            return @{@"kind": @"file", @"path": fu.path};
        }
    }

    // 2) Web URL drag from Safari / Chrome address bar or hyperlink
    NSString *urlStr = [pb stringForType:NSPasteboardTypeURL];
    if (urlStr.length == 0) urlStr = [pb stringForType:@"public.url"];
    urlStr = [urlStr stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *plain = [pb stringForType:NSPasteboardTypeString];
    if (plain.length == 0) plain = [pb stringForType:@"public.utf8-plain-text"];
    if (plain.length == 0) plain = [pb stringForType:@"public.plain-text"];
    NSString *plainTrim = [plain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (isSingleHttpURLString(urlStr) && (plainTrim.length == 0 || isSingleHttpURLString(plainTrim) || plainTrim.length < 140)) {
        return @{@"kind": @"url", @"url": urlStr};
    }
    if (isSingleHttpURLString(plainTrim)) {
        return @{@"kind": @"url", @"url": plainTrim};
    }

    // 3) Browser HTML + plain text selection drag/copy
    NSString *htmlStr = [pb stringForType:NSPasteboardTypeHTML];
    if (htmlStr.length == 0) htmlStr = [pb stringForType:@"public.html"];
    if (htmlStr.length > 20 && plainTrim.length > 0) {
        return @{@"kind": @"html", @"text": plainTrim, @"html": htmlStr};
    }

    // 4) Plain text / RTF fallback
    if (plainTrim.length == 0) {
        NSData *rtf = [pb dataForType:NSPasteboardTypeRTF];
        if (rtf.length > 0) {
            NSAttributedString *as = [[NSAttributedString alloc] initWithRTF:rtf documentAttributes:nil];
            plainTrim = [as.string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    return plainTrim.length > 0 ? @{@"kind": @"text", @"text": plainTrim} : nil;
}

static NSString *extractTextFromPasteboard(NSPasteboard *pb) {
    NSDictionary *p = extractPayloadFromPasteboard(pb);
    if (!p) return nil;
    if ([p[@"kind"] isEqualToString:@"text"] || [p[@"kind"] isEqualToString:@"html"]) return p[@"text"];
    if ([p[@"kind"] isEqualToString:@"url"]) return p[@"url"];
    return nil;
}

static NSString *repairPDFTextWraps(NSString *raw) {
    if (raw.length == 0) return @"";
    NSString *s = [[raw stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
                   stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    s = [s stringByReplacingOccurrencesOfString:@"\u00AD" withString:@""];
    NSError *reErr = nil;
    NSRegularExpression *hyphRe = [NSRegularExpression regularExpressionWithPattern:@"([A-Za-zÄÖÜäöüß])-\\n([a-zäöüß])" options:0 error:&reErr];
    if (hyphRe) s = [hyphRe stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@"$1$2"];
    NSArray<NSString *> *paras = [s componentsSeparatedByString:@"\n\n"];
    NSMutableArray<NSString *> *outParas = [NSMutableArray array];
    for (NSString *para in paras) {
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        for (NSString *ln in [para componentsSeparatedByString:@"\n"]) {
            NSString *t = [ln stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (t.length > 0) [lines addObject:t];
        }
        if (lines.count == 0) continue;
        NSMutableString *merged = [lines[0] mutableCopy];
        for (NSUInteger i = 1; i < lines.count; i++) {
            NSString *ln = lines[i];
            unichar lastCh = merged.length > 0 ? [merged characterAtIndex:merged.length - 1] : 0;
            BOOL endsSent = (lastCh == '.' || lastCh == '!' || lastCh == '?' || lastCh == ':');
            if (endsSent && ln.length <= 68) {
                [merged appendFormat:@"\n%@", ln];
            } else {
                [merged appendFormat:@" %@", ln];
            }
        }
        [outParas addObject:merged];
    }
    return [[outParas componentsJoinedByString:@"\n\n"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSDictionary *extractNativePDFDocument(NSString *path) {
    NSURL *u = [NSURL fileURLWithPath:path];
    PDFDocument *doc = [[PDFDocument alloc] initWithURL:u];
    if (!doc || doc.pageCount == 0) {
        return @{@"ok": @NO, @"error": L(@"PDF konnte nicht geöffnet werden oder enthält keine Seiten.", @"Could not open PDF or it has no pages.")};
    }
    NSString *title = doc.documentAttributes[PDFDocumentTitleAttribute];
    if (![title isKindOfClass:[NSString class]] || [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length == 0) {
        title = [[path lastPathComponent] stringByDeletingPathExtension];
    }
    NSUInteger pageCount = doc.pageCount;
    NSMutableArray<NSDictionary *> *outlineStops = [NSMutableArray array];
    PDFOutline *root = doc.outlineRoot;
    if (root && root.numberOfChildren >= 2) {
        NSUInteger maxStops = MIN(root.numberOfChildren, (NSUInteger)80);
        for (NSUInteger i = 0; i < maxStops; i++) {
            PDFOutline *child = [root childAtIndex:i];
            PDFPage *pg = child.destination.page;
            if (!pg && [child.action isKindOfClass:[PDFActionGoTo class]]) {
                pg = ((PDFActionGoTo *)child.action).destination.page;
            }
            if (!pg) continue;
            NSUInteger pIdx = [doc indexForPage:pg];
            if (pIdx == NSNotFound || pIdx >= pageCount) continue;
            NSString *lbl = [child.label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (lbl.length == 0) lbl = [NSString stringWithFormat:@"Kapitel %lu", (unsigned long)(outlineStops.count + 1)];
            if (outlineStops.count == 0 || [outlineStops.lastObject[@"page"] unsignedIntegerValue] < pIdx) {
                [outlineStops addObject:@{@"title": lbl, @"page": @(pIdx)}];
            }
        }
    }

    NSMutableArray<NSDictionary *> *chapters = [NSMutableArray array];
    if (outlineStops.count >= 2) {
        for (NSUInteger i = 0; i < outlineStops.count; i++) {
            NSUInteger startP = [outlineStops[i][@"page"] unsignedIntegerValue];
            NSUInteger endP = (i + 1 < outlineStops.count) ? [outlineStops[i + 1][@"page"] unsignedIntegerValue] : pageCount;
            if (endP <= startP) endP = MIN(pageCount, startP + 1);
            NSMutableString *buf = [NSMutableString string];
            for (NSUInteger p = startP; p < endP; p++) {
                NSString *pt = [doc pageAtIndex:p].string;
                if (pt.length > 0) {
                    if (buf.length > 0) [buf appendString:@"\n\n"];
                    [buf appendString:pt];
                }
            }
            NSString *clean = repairPDFTextWraps(buf);
            if (clean.length > 0) {
                [chapters addObject:@{@"title": outlineStops[i][@"title"], @"text": clean}];
            }
        }
    }
    if (chapters.count == 0) {
        NSMutableString *buf = [NSMutableString string];
        for (NSUInteger p = 0; p < pageCount; p++) {
            NSString *pt = [doc pageAtIndex:p].string;
            if (pt.length > 0) {
                if (buf.length > 0) [buf appendString:@"\n\n"];
                [buf appendString:pt];
            }
        }
        NSString *clean = repairPDFTextWraps(buf);
        if (clean.length == 0) {
            return @{@"ok": @NO, @"error": L(@"PDF enthält keinen extrahierbaren Text (vermutlich reiner Scan ohne OCR).", @"PDF has no extractable text (likely a scanned image without OCR).")};
        }
        [chapters addObject:@{@"title": title, @"text": clean}];
    }
    return @{@"ok": @YES, @"sourceType": @"pdf", @"title": title, @"chapters": chapters};
}

@interface KittenWebView : WKWebView
@property (nonatomic, assign) BOOL acceptsFirstClick;
@property (nonatomic, assign) BOOL allowTitlebarDoubleClickZoom;
@property (nonatomic, copy) BOOL (^shouldDragAtPoint)(NSPoint topLeftPoint);
@property (nonatomic, copy) void (^onDidWindowDrag)(void);
@property (nonatomic, copy) void (^onHeaderDoubleClick)(void);
@property (nonatomic, copy) void (^onExternalDragHover)(BOOL hovering);
@property (nonatomic, copy) BOOL (^onExternalPayloadDrop)(NSDictionary *payload);
@end

@implementation KittenWebView {
    BOOL _handlingExternalDrop;
}

- (instancetype)initWithFrame:(NSRect)frame configuration:(WKWebViewConfiguration *)configuration {
    self = [super initWithFrame:frame configuration:configuration];
    if (self) {
        NSMutableSet<NSPasteboardType> *types = [NSMutableSet setWithArray:self.registeredDraggedTypes ?: @[]];
        [types addObjectsFromArray:@[NSPasteboardTypeString, NSPasteboardTypeRTF, NSPasteboardTypeFileURL,
                                     NSPasteboardTypeURL, NSPasteboardTypeHTML,
                                     @"public.url", @"public.html", @"public.utf8-plain-text", @"public.plain-text"]];
        [self registerForDraggedTypes:types.allObjects];
    }
    return self;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return self.acceptsFirstClick ? YES : [super acceptsFirstMouse:event];
}

- (void)mouseDown:(NSEvent *)event {
    if (event.type == NSEventTypeLeftMouseDown &&
        !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift)) &&
        self.shouldDragAtPoint) {
        NSPoint loc = [self convertPoint:event.locationInWindow fromView:nil];
        CGFloat yFromTop = self.isFlipped ? loc.y : (self.bounds.size.height - loc.y);
        if (self.shouldDragAtPoint(NSMakePoint(loc.x, yFromTop))) {
            if (event.clickCount == 2) {
                if (self.allowTitlebarDoubleClickZoom) {
                    [self.window performZoom:nil];
                    return;
                }
                if (self.onHeaderDoubleClick) {
                    self.onHeaderDoubleClick();
                    return;
                }
            }
            if (event.clickCount == 1) {
                [self.window performWindowDragWithEvent:event];
                if (self.onDidWindowDrag) self.onDidWindowDrag();
                return;
            }
        }
    }
    [super mouseDown:event];
}

- (BOOL)isExternalTextDrag:(id<NSDraggingInfo>)sender {
    if (!self.onExternalPayloadDrop) return NO;
    id src = sender.draggingSource;
    if ([src isKindOfClass:[NSView class]] && [(NSView *)src isDescendantOf:self]) return NO;
    return (extractPayloadFromPasteboard(sender.draggingPasteboard) != nil);
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    if ([self isExternalTextDrag:sender]) {
        _handlingExternalDrop = YES;
        if (self.onExternalDragHover) self.onExternalDragHover(YES);
        return NSDragOperationCopy;
    }
    _handlingExternalDrop = NO;
    return [super draggingEntered:sender];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    if (_handlingExternalDrop) return NSDragOperationCopy;
    return [super draggingUpdated:sender];
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    if (_handlingExternalDrop) {
        _handlingExternalDrop = NO;
        if (self.onExternalDragHover) self.onExternalDragHover(NO);
        return;
    }
    [super draggingExited:sender];
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    if (_handlingExternalDrop) return YES;
    return [super prepareForDragOperation:sender];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    if (_handlingExternalDrop) {
        _handlingExternalDrop = NO;
        if (self.onExternalDragHover) self.onExternalDragHover(NO);
        NSDictionary *payload = extractPayloadFromPasteboard(sender.draggingPasteboard);
        if (payload && self.onExternalPayloadDrop) {
            return self.onExternalPayloadDrop(payload);
        }
        return NO;
    }
    return [super performDragOperation:sender];
}

- (void)concludeDragOperation:(id<NSDraggingInfo>)sender {
    if (_handlingExternalDrop) {
        _handlingExternalDrop = NO;
        return;
    }
    [super concludeDragOperation:sender];
}

// Defensive filter: strip all WebKit browser/animation/Apple-Speech items if a native menu ever opens.
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)event {
    [super willOpenMenu:menu withEvent:event];
    static NSSet<NSString *> *blockedIds = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        blockedIds = [NSSet setWithObjects:
            @"WKMenuItemIdentifierReload",
            @"WKMenuItemIdentifierGoBack",
            @"WKMenuItemIdentifierGoForward",
            @"WKMenuItemIdentifierStop",
            @"WKMenuItemIdentifierOpenLink",
            @"WKMenuItemIdentifierOpenLinkInNewWindow",
            @"WKMenuItemIdentifierDownloadLinkedFile",
            @"WKMenuItemIdentifierCopyLink",
            @"WKMenuItemIdentifierOpenImageInNewWindow",
            @"WKMenuItemIdentifierDownloadImage",
            @"WKMenuItemIdentifierCopyImage",
            @"WKMenuItemIdentifierOpenFrameInNewWindow",
            @"WKMenuItemIdentifierSpeechMenu",
            @"WKMenuItemIdentifierPlayAllAnimations",
            @"WKMenuItemIdentifierPauseAllAnimations",
            @"WKMenuItemIdentifierInspectElement",
            nil];
    });
    for (NSMenuItem *item in [menu.itemArray copy]) {
        if (item.isSeparatorItem) continue;
        NSString *ident = item.identifier ?: @"";
        NSString *title = item.title ?: @"";
        BOOL remove = [blockedIds containsObject:ident] ||
            [title isEqualToString:@"Reload"] ||
            [title isEqualToString:@"Neu laden"] ||
            [title containsString:@"Animations"] ||
            [title containsString:@"Animationen"] ||
            [title isEqualToString:@"Speech"] ||
            [title isEqualToString:@"Sprachausgabe"] ||
            [title isEqualToString:@"Inspect Element"] ||
            [title isEqualToString:@"Element-Informationen"];
        if (remove) [menu removeItem:item];
    }
    // Collapse leading, trailing, or consecutive separators.
    BOOL prevSep = YES;
    for (NSMenuItem *item in [menu.itemArray copy]) {
        if (item.isSeparatorItem) {
            if (prevSep) [menu removeItem:item];
            prevSep = YES;
        } else {
            prevSep = NO;
        }
    }
    while (menu.numberOfItems > 0 && [menu itemAtIndex:menu.numberOfItems - 1].isSeparatorItem) {
        [menu removeItemAtIndex:menu.numberOfItems - 1];
    }
}

@end

@interface KittenMenuAction : NSObject
@property (nonatomic, copy) void (^handler)(void);
- (void)invoke:(id)sender;
@end

@implementation KittenMenuAction
- (void)invoke:(id)sender {
    (void)sender;
    if (self.handler) self.handler();
}
@end

static NSMenuItem *addContextBlockItem(NSMenu *menu, NSString *title, NSString *keyEq, NSEventModifierFlags mods, BOOL enabled, void (^handler)(void)) {
    KittenMenuAction *act = [[KittenMenuAction alloc] init];
    act.handler = handler;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(invoke:) keyEquivalent:(keyEq ?: @"")];
    if (keyEq.length > 0) item.keyEquivalentModifierMask = mods;
    item.target = act;
    item.representedObject = act;
    item.enabled = enabled;
    [menu addItem:item];
    return item;
}

static NSMenuItem *addContextResponderItem(NSMenu *menu, NSString *title, SEL action, NSString *keyEq, NSEventModifierFlags mods, BOOL enabled) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:(keyEq ?: @"")];
    if (keyEq.length > 0) item.keyEquivalentModifierMask = mods;
    item.target = nil;
    item.enabled = enabled;
    [menu addItem:item];
    return item;
}

static void copyStringToPasteboard(NSString *text) {
    if (text.length == 0) return;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString:text forType:NSPasteboardTypeString];
}

static NSString *cleanLookupTerm(NSString *raw) {
    if (![raw isKindOfClass:[NSString class]]) return nil;
    NSMutableCharacterSet *trim = [[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy];
    [trim formUnionWithCharacterSet:[NSCharacterSet punctuationCharacterSet]];
    [trim addCharactersInString:@"„“”«»‚‘’\"'()[]{}<>–—"];
    NSString *cleaned = [raw stringByTrimmingCharactersInSet:trim];
    if (cleaned.length == 0) return nil;
    if (cleaned.length > 64) cleaned = [cleaned substringToIndex:64];
    return cleaned;
}

static void showNativeLookUpInWebView(WKWebView *webView, NSString *rawTerm, NSPoint viewPt) {
    NSString *term = cleanLookupTerm(rawTerm);
    if (!webView || term.length == 0) return;
    NSAttributedString *attr = [[NSAttributedString alloc] initWithString:term
                                                               attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:14.0]}];
    [webView showDefinitionForAttributedString:attr atPoint:viewPt];
}

// ============================================================================
// Selected-Text Capture (Weg 1: Tier 1 AXUIElement + Tier 2 Private Cmd+C with
// full clipboard preservation) & Layout-Aware Carbon Hotkey Formatting
// ============================================================================
static NSString *captureAXSelectedText(void) {
    if (!AXIsProcessTrusted()) return nil;
    AXUIElementRef sysWide = AXUIElementCreateSystemWide();
    if (!sysWide) return nil;
    CFTypeRef focusedRef = NULL;
    AXError err = AXUIElementCopyAttributeValue(sysWide, kAXFocusedUIElementAttribute, &focusedRef);
    CFRelease(sysWide);
    if (err != kAXErrorSuccess || !focusedRef) return nil;
    AXUIElementRef focused = (AXUIElementRef)focusedRef;

    NSString *result = nil;
    CFTypeRef selTextRef = NULL;
    if (AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute, &selTextRef) == kAXErrorSuccess && selTextRef) {
        if (CFGetTypeID(selTextRef) == CFStringGetTypeID()) {
            NSString *s = [(__bridge NSString *)selTextRef stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (s.length > 0) result = s;
        }
        CFRelease(selTextRef);
    }
    if (!result) {
        CFTypeRef rangeRef = NULL;
        if (AXUIElementCopyAttributeValue(focused, kAXSelectedTextRangeAttribute, &rangeRef) == kAXErrorSuccess && rangeRef) {
            CFTypeRef strRef = NULL;
            if (AXUIElementCopyParameterizedAttributeValue(focused, kAXStringForRangeParameterizedAttribute, rangeRef, &strRef) == kAXErrorSuccess && strRef) {
                if (CFGetTypeID(strRef) == CFStringGetTypeID()) {
                    NSString *s = [(__bridge NSString *)strRef stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (s.length > 0) result = s;
                }
                CFRelease(strRef);
            }
            CFRelease(rangeRef);
        }
    }
    CFRelease(focused);
    return result;
}

static NSArray<NSDictionary<NSPasteboardType, NSData *> *> *snapshotPasteboard(NSPasteboard *pb) {
    NSMutableArray *snap = [NSMutableArray array];
    for (NSPasteboardItem *item in pb.pasteboardItems) {
        NSMutableDictionary<NSPasteboardType, NSData *> *dict = [NSMutableDictionary dictionary];
        for (NSPasteboardType t in item.types) {
            NSData *d = [item dataForType:t];
            if (d) dict[t] = d;
        }
        if (dict.count > 0) [snap addObject:dict];
    }
    return snap;
}

static void restorePasteboard(NSPasteboard *pb, NSArray<NSDictionary<NSPasteboardType, NSData *> *> *snap) {
    [pb clearContents];
    if (snap.count == 0) return;
    NSMutableArray<NSPasteboardItem *> *items = [NSMutableArray arrayWithCapacity:snap.count];
    for (NSDictionary<NSPasteboardType, NSData *> *dict in snap) {
        NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType t in dict) {
            [item setData:dict[t] forType:t];
        }
        [items addObject:item];
    }
    [pb writeObjects:items];
}

static void postPrivateSyntheticCopy(void) {
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStatePrivate);
    CGEventRef down = CGEventCreateKeyboardEvent(src, (CGKeyCode)8, true);  // kVK_ANSI_C
    CGEventSetFlags(down, kCGEventFlagMaskCommand);
    CGEventRef up = CGEventCreateKeyboardEvent(src, (CGKeyCode)8, false);
    CGEventSetFlags(up, kCGEventFlagMaskCommand);
    CGEventPost(kCGSessionEventTap, down);
    usleep(12000);
    CGEventPost(kCGSessionEventTap, up);
    CFRelease(down);
    CFRelease(up);
    if (src) CFRelease(src);
}

static NSString *keyLabelForCarbonKeyCode(UInt32 keyCode) {
    switch (keyCode) {
        case 36:  return @"↩";
        case 76:  return @"⌤";
        case 49:  return @"␣";
        case 48:  return @"⇥";
        case 51:  return @"⌫";
        case 117: return @"⌦";
        case 53:  return @"⎋";
        case 123: return @"←";
        case 124: return @"→";
        case 125: return @"↓";
        case 126: return @"↑";
        case 122: return @"F1";
        case 120: return @"F2";
        case 99:  return @"F3";
        case 118: return @"F4";
        case 96:  return @"F5";
        case 97:  return @"F6";
        case 98:  return @"F7";
        case 100: return @"F8";
        case 101: return @"F9";
        case 109: return @"F10";
        case 103: return @"F11";
        case 111: return @"F12";
        default: break;
    }
    TISInputSourceRef src = TISCopyCurrentKeyboardLayoutInputSource();
    if (src) {
        CFDataRef layoutData = (CFDataRef)TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData);
        if (layoutData) {
            const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(layoutData);
            if (layout) {
                UInt32 deadKeyState = 0;
                UniChar chars[4] = {0};
                UniCharCount actualLen = 0;
                if (UCKeyTranslate(layout, (UInt16)keyCode, kUCKeyActionDisplay, 0, LMGetKbdType(),
                                   kUCKeyTranslateNoDeadKeysBit, &deadKeyState, 4, &actualLen, chars) == noErr && actualLen > 0) {
                    NSString *s = [[NSString stringWithCharacters:chars length:actualLen] uppercaseString];
                    CFRelease(src);
                    if (s.length > 0 && ![s isEqualToString:@" "]) return s;
                }
            }
        }
        CFRelease(src);
    }
    return [NSString stringWithFormat:@"#%u", (unsigned)keyCode];
}

static NSString *formatCarbonHotKey(UInt32 keyCode, UInt32 carbonMods) {
    NSMutableString *out = [NSMutableString string];
    if (carbonMods & controlKey) [out appendString:@"⌃"];
    if (carbonMods & optionKey)  [out appendString:@"⌥"];
    if (carbonMods & shiftKey)   [out appendString:@"⇧"];
    if (carbonMods & cmdKey)     [out appendString:@"⌘"];
    [out appendString:keyLabelForCarbonKeyCode(keyCode)];
    return out;
}

static NSString *cocoaKeyEquivalentForCarbonKeyCode(UInt32 keyCode) {
    if (keyCode == 36 || keyCode == 76) return @"\r";
    if (keyCode == 49) return @" ";
    if (keyCode == 48) return @"\t";
    NSString *lbl = keyLabelForCarbonKeyCode(keyCode);
    if (lbl.length == 1) return [lbl lowercaseString];
    return @"";
}

static NSEventModifierFlags cocoaModifiersFromCarbonMods(UInt32 carbonMods) {
    NSEventModifierFlags f = 0;
    if (carbonMods & cmdKey)     f |= NSEventModifierFlagCommand;
    if (carbonMods & optionKey)  f |= NSEventModifierFlagOption;
    if (carbonMods & shiftKey)   f |= NSEventModifierFlagShift;
    if (carbonMods & controlKey) f |= NSEventModifierFlagControl;
    return f;
}

static UInt32 carbonModsFromDict(NSDictionary *d) {
    if (![d isKindOfClass:[NSDictionary class]]) return 0;
    UInt32 m = 0;
    if ([d[@"cmd"] boolValue])   m |= cmdKey;
    if ([d[@"opt"] boolValue])   m |= optionKey;
    if ([d[@"shift"] boolValue]) m |= shiftKey;
    if ([d[@"ctrl"] boolValue])  m |= controlKey;
    return m;
}

static NSDictionary *dictFromCarbonMods(UInt32 m) {
    return @{
        @"cmd": @((m & cmdKey) != 0),
        @"opt": @((m & optionKey) != 0),
        @"shift": @((m & shiftKey) != 0),
        @"ctrl": @((m & controlKey) != 0)
    };
}

static BOOL isReservedGlobalHotKey(UInt32 keyCode, UInt32 carbonMods) {
    // Block standard macOS & KittenReader app-local Command-only shortcuts from being hijacked globally.
    if (carbonMods == cmdKey) {
        switch (keyCode) {
            case 0:   // Cmd+A (Select All)
            case 3:   // Cmd+F (Find)
            case 4:   // Cmd+H (Hide)
            case 6:   // Cmd+Z (Undo)
            case 7:   // Cmd+X (Cut)
            case 8:   // Cmd+C (Copy - also needed by Tier 2!)
            case 9:   // Cmd+V (Paste)
            case 12:  // Cmd+Q (Quit)
            case 13:  // Cmd+W (Close)
            case 14:  // Cmd+E (Export)
            case 18:  // Cmd+1 (Tab 1)
            case 19:  // Cmd+2 (Tab 2)
            case 20:  // Cmd+3 (Tab 3)
            case 21:  // Cmd+4 (Tab 4)
            case 24:  // Cmd+= (Zoom in)
            case 27:  // Cmd+- (Zoom out)
            case 29:  // Cmd+0 (Reset zoom)
            case 31:  // Cmd+O (Open/Import)
            case 36:  // Cmd+Return (In-app play/pause)
            case 43:  // Cmd+, (Settings)
            case 46:  // Cmd+M (Minimize)
            case 47:  // Cmd+. (Stop)
            case 48:  // Cmd+Tab (App Switcher)
            case 49:  // Cmd+Space (Spotlight)
                return YES;
            default:
                break;
        }
    }
    return NO;
}

// MARK: - Superwhisper-Style Floating Non-Activating HUD Overlay (WKWebView Classic & Mini)

@interface KittenHUDPanel : NSPanel
@end

@implementation KittenHUDPanel
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@protocol OverlayActionDelegate <NSObject>
- (void)overlayDidRequestStopAtWord:(NSInteger)wordIndex;
- (void)overlayDidRequestResumeFromWord:(NSInteger)wordIndex;
- (void)overlayDidRequestSeekWord:(NSInteger)wordIndex;
- (void)overlayDidSetBookmark:(NSInteger)wordIndex rangeEnd:(NSInteger)rangeEnd;
- (void)overlayDidRequestReset;
- (void)overlayDidChangeMode:(NSString *)mode;
- (void)overlayDidRequestClose;
- (void)overlayDidReceiveDroppedPayload:(NSDictionary *)payload;
- (void)overlayDidReceiveDroppedText:(NSString *)text;
- (void)overlayDidRequestPrepareClipboard;
- (void)overlayDidChangeSpeed:(double)speed atWord:(NSInteger)currentWord;
- (void)overlayDidRequestOpenMain;
- (void)overlayDidRequestContextMenu:(NSDictionary *)payload inWebView:(WKWebView *)webView;
@end

static NSImage *roundedHUDMaskImage(CGFloat radius) {
    CGFloat side = radius * 2.0 + 2.0;
    NSImage *img = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    img.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    img.resizingMode = NSImageResizingModeStretch;
    return img;
}

static void addKittenHeadSubpath(CGMutablePathRef path) {
    CGPathMoveToPoint(path, NULL, 4.0, 13.4);
    CGPathAddLineToPoint(path, NULL, 4.7, 5.1);
    CGPathAddQuadCurveToPoint(path, NULL, 4.9, 3.8, 6.2, 4.4);
    CGPathAddLineToPoint(path, NULL, 9.3, 6.7);
    CGPathAddQuadCurveToPoint(path, NULL, 12.0, 6.1, 14.7, 6.7);
    CGPathAddLineToPoint(path, NULL, 17.8, 4.4);
    CGPathAddQuadCurveToPoint(path, NULL, 19.1, 3.8, 19.3, 5.1);
    CGPathAddLineToPoint(path, NULL, 20.0, 13.4);
    CGPathAddCurveToPoint(path, NULL, 20.0, 17.8, 16.7, 20.3, 12.0, 20.3);
    CGPathAddCurveToPoint(path, NULL, 7.3, 20.3, 4.0, 17.8, 4.0, 13.4);
    CGPathCloseSubpath(path);
}

static NSImage *createKittenMenuBarIcon(void) {
    NSImage *img = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        CGContextSaveGState(ctx);
        CGFloat sc = 18.0 / 24.0;
        CGContextScaleCTM(ctx, sc, sc);
        CGMutablePathRef path = CGPathCreateMutable();
        addKittenHeadSubpath(path);
        CGPathAddEllipseInRect(path, NULL, CGRectMake(9.1 - 1.35, 12.5 - 1.50, 2.70, 3.00));
        CGPathAddEllipseInRect(path, NULL, CGRectMake(14.9 - 1.35, 12.5 - 1.50, 2.70, 3.00));
        CGPathMoveToPoint(path, NULL, 10.75, 14.55);
        CGPathAddQuadCurveToPoint(path, NULL, 12.0, 14.10, 13.25, 14.55);
        CGPathAddQuadCurveToPoint(path, NULL, 12.50, 15.90, 12.0, 16.00);
        CGPathAddQuadCurveToPoint(path, NULL, 11.50, 15.90, 10.75, 14.55);
        CGPathCloseSubpath(path);
        CGContextSetFillColorWithColor(ctx, [NSColor blackColor].CGColor);
        CGContextAddPath(ctx, path);
        CGContextEOFillPath(ctx);
        CGPathRelease(path);
        CGContextRestoreGState(ctx);
        return YES;
    }];
    img.template = YES;
    return img;
}

static NSColor *kittenRGB(int r, int g, int b) {
    return [NSColor colorWithSRGBRed:(r / 255.0) green:(g / 255.0) blue:(b / 255.0) alpha:1.0];
}

static NSImage *createThemedKittenAppIcon(NSString *theme, NSString *mode) {
    BOOL light = [mode isEqualToString:@"light"];
    NSColor *bgTop, *bgBot, *rimCol, *catCol, *faceCol;
    if ([theme isEqualToString:@"pineEmber"]) {
        if (light) {
            bgTop = kittenRGB(255, 252, 247); bgBot = kittenRGB(240, 232, 218);
            rimCol = kittenRGB(196, 201, 193); catCol = kittenRGB(32, 66, 66); faceCol = kittenRGB(248, 243, 234);
        } else {
            bgTop = kittenRGB(34, 70, 70); bgBot = kittenRGB(20, 43, 43);
            rimCol = kittenRGB(84, 104, 86); catCol = kittenRGB(249, 201, 130); faceCol = kittenRGB(25, 52, 52);
        }
    } else if ([theme isEqualToString:@"obsidianPlum"]) {
        if (light) {
            bgTop = kittenRGB(255, 250, 247); bgBot = kittenRGB(242, 229, 220);
            rimCol = kittenRGB(212, 194, 196); catCol = kittenRGB(74, 44, 63); faceCol = kittenRGB(250, 239, 233);
        } else {
            bgTop = kittenRGB(66, 38, 55); bgBot = kittenRGB(38, 22, 32);
            rimCol = kittenRGB(110, 68, 76); catCol = kittenRGB(244, 163, 132); faceCol = kittenRGB(48, 28, 40);
        }
    } else {
        if (light) {
            bgTop = kittenRGB(255, 255, 255); bgBot = kittenRGB(239, 242, 244);
            rimCol = kittenRGB(222, 198, 190); catCol = kittenRGB(168, 50, 15); faceCol = kittenRGB(248, 249, 250);
        } else {
            bgTop = kittenRGB(34, 25, 18); bgBot = kittenRGB(20, 15, 10);
            rimCol = kittenRGB(90, 57, 24); catCol = kittenRGB(255, 148, 8); faceCol = kittenRGB(24, 18, 13);
        }
    }

    return [NSImage imageWithSize:NSMakeSize(512, 512) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        CGContextSaveGState(ctx);
        CGFloat s = rect.size.width;
        CGFloat m = s * (88.0 / 1024.0);
        CGFloat rad = s * (196.0 / 1024.0);
        NSRect sq = NSMakeRect(m, m, s - 2.0 * m, s - 2.0 * m);
        NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:sq xRadius:rad yRadius:rad];
        [clip addClip];

        NSGradient *grad = [[NSGradient alloc] initWithStartingColor:bgTop endingColor:bgBot];
        [grad drawInRect:sq angle:90.0];

        CGFloat rimW = s * (12.0 / 1024.0);
        NSRect rimRect = NSInsetRect(sq, rimW * 0.5, rimW * 0.5);
        NSBezierPath *rimPath = [NSBezierPath bezierPathWithRoundedRect:rimRect xRadius:(rad - rimW * 0.5) yRadius:(rad - rimW * 0.5)];
        rimPath.lineWidth = rimW;
        [rimCol setStroke];
        [rimPath stroke];

        CGFloat ox = s * (116.0 / 1024.0);
        CGFloat sc = s * (33.0 / 1024.0);
        CGContextTranslateCTM(ctx, ox, ox);
        CGContextScaleCTM(ctx, sc, sc);

        CGMutablePathRef head = CGPathCreateMutable();
        addKittenHeadSubpath(head);
        CGContextSetFillColorWithColor(ctx, catCol.CGColor);
        CGContextAddPath(ctx, head);
        CGContextFillPath(ctx);
        CGPathRelease(head);

        CGContextSetFillColorWithColor(ctx, faceCol.CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(9.1 - 1.15, 12.5 - 1.30, 2.30, 2.60));
        CGContextFillEllipseInRect(ctx, CGRectMake(14.9 - 1.15, 12.5 - 1.30, 2.30, 2.60));

        CGMutablePathRef nose = CGPathCreateMutable();
        CGPathMoveToPoint(nose, NULL, 10.95, 14.45);
        CGPathAddQuadCurveToPoint(nose, NULL, 12.0, 14.05, 13.05, 14.45);
        CGPathAddQuadCurveToPoint(nose, NULL, 12.45, 15.60, 12.0, 15.70);
        CGPathAddQuadCurveToPoint(nose, NULL, 11.55, 15.60, 10.95, 14.45);
        CGPathCloseSubpath(nose);
        CGContextAddPath(ctx, nose);
        CGContextFillPath(ctx);
        CGPathRelease(nose);

        CGMutablePathRef mouth = CGPathCreateMutable();
        CGPathMoveToPoint(mouth, NULL, 10.45, 16.65);
        CGPathAddQuadCurveToPoint(mouth, NULL, 11.2, 17.45, 12.0, 16.55);
        CGPathAddQuadCurveToPoint(mouth, NULL, 12.8, 17.45, 13.55, 16.65);
        CGContextSetStrokeColorWithColor(ctx, faceCol.CGColor);
        CGContextSetLineWidth(ctx, 0.92);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        CGContextAddPath(ctx, mouth);
        CGContextStrokePath(ctx);
        CGPathRelease(mouth);

        CGContextRestoreGState(ctx);
        return YES;
    }];
}

@interface FloatingOverlayController : NSObject <WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate>
@property (weak) id<OverlayActionDelegate> delegate;
@property (nonatomic, readonly) BOOL isVisible;
- (void)showWithPayload:(NSDictionary *)payload animated:(BOOL)animated;
- (void)pushStatePayload:(NSDictionary *)payload;
- (void)pushChunk:(NSDictionary *)chunk;
- (void)hide;
- (void)fadeOut;
- (void)resetCustomOrigin;
- (void)refreshAppearanceWithTheme:(NSString *)theme mode:(NSString *)mode uiLang:(NSString *)uiLang layout:(NSString *)layout hideHairlines:(BOOL)hideHairlines readerFontSize:(NSString *)readerFontSize;
- (void)teardown;
- (void)captureSnapshotToFile:(NSString *)path payload:(NSDictionary *)payload completion:(void (^)(void))done;
@end

@implementation FloatingOverlayController {
    KittenHUDPanel *_panel;
    NSVisualEffectView *_glassView;
    KittenWebView *_webView;
    BOOL _webReady;
    BOOL _isShown;
    NSDictionary *_pendingPayload;
    NSString *_currentLayout;
    CGFloat _dragHeaderBottom;
    CGFloat _dragActionsLeft;
    NSRect _dragSpeedRect;
    BOOL _hasCustomOrigin;
    NSRect _customFrame;
    BOOL _isProgrammaticMove;
    NSUInteger _moveAnimToken;
    NSUInteger _fadeToken;
}

- (BOOL)isVisible {
    return (_panel != nil && _isShown);
}

- (NSSize)sizeForLayout:(NSString *)layout {
    return [layout isEqualToString:@"mini"] ? NSMakeSize(340, 54) : NSMakeSize(464, 174);
}

- (void)resetCustomOrigin {
    _hasCustomOrigin = NO;
}

- (void)ensurePanel {
    if (_panel) return;
    _currentLayout = [[NSUserDefaults standardUserDefaults] stringForKey:kOverlayModeKey] ?: @"classic";
    NSSize sz = [self sizeForLayout:_currentLayout];
    NSRect rect = NSMakeRect(0, 0, sz.width, sz.height);

    _panel = [[KittenHUDPanel alloc] initWithContentRect:rect
                                               styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
    _panel.floatingPanel = YES;
    _panel.becomesKeyOnlyIfNeeded = YES;
    _panel.level = NSFloatingWindowLevel;
    _panel.collectionBehavior = (NSWindowCollectionBehaviorCanJoinAllSpaces |
                                 NSWindowCollectionBehaviorFullScreenAuxiliary |
                                 NSWindowCollectionBehaviorIgnoresCycle);
    _panel.backgroundColor = [NSColor clearColor];
    _panel.opaque = NO;
    _panel.hasShadow = YES;
    _panel.hidesOnDeactivate = NO;
    _panel.releasedWhenClosed = NO;
    _panel.delegate = self;

    _glassView = [[NSVisualEffectView alloc] initWithFrame:rect];
    _glassView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _glassView.material = NSVisualEffectMaterialHUDWindow;
    _glassView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _glassView.state = NSVisualEffectStateActive;
    _glassView.maskImage = roundedHUDMaskImage(16.0);
    _glassView.wantsLayer = YES;
    _glassView.layer.cornerRadius = 16.0;
    _glassView.layer.masksToBounds = YES;
    _panel.contentView = _glassView;

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    WeakScriptProxy *proxy = [[WeakScriptProxy alloc] initWithTarget:self];
    [cfg.userContentController addScriptMessageHandler:proxy name:@"kittenOverlay"];

    _dragHeaderBottom = 54.0;
    _dragActionsLeft = sz.width - 144.0;
    _dragSpeedRect = NSZeroRect;

    _webView = [[KittenWebView alloc] initWithFrame:rect configuration:cfg];
    _webView.acceptsFirstClick = YES;
    _webView.allowTitlebarDoubleClickZoom = NO;
    __weak typeof(self) weakSelf = self;
    _webView.shouldDragAtPoint = ^BOOL(NSPoint pt) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_panel) return NO;
        if (!NSIsEmptyRect(s->_dragSpeedRect) && NSPointInRect(pt, NSInsetRect(s->_dragSpeedRect, -3.0, -3.0))) {
            return NO;
        }
        CGFloat maxY = (s->_dragHeaderBottom > 24.0) ? s->_dragHeaderBottom : 54.0;
        CGFloat maxX = (s->_dragActionsLeft > 40.0) ? (s->_dragActionsLeft - 4.0) : (s->_webView.bounds.size.width - 144.0);
        return (pt.y >= 0.0 && pt.y <= maxY && pt.x >= 0.0 && pt.x < maxX);
    };
    _webView.onHeaderDoubleClick = ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (s) [s.delegate overlayDidRequestOpenMain];
    };
    _webView.onDidWindowDrag = ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_panel) return;
        s->_hasCustomOrigin = YES;
        s->_customFrame = s->_panel.frame;
    };
    _webView.onExternalDragHover = ^(BOOL hovering) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_webReady || !s->_webView) return;
        NSString *js = hovering
            ? @"window.__kittenOverlayDropHover && window.__kittenOverlayDropHover(true);"
            : @"window.__kittenOverlayDropHover && window.__kittenOverlayDropHover(false);";
        [s->_webView evaluateJavaScript:js completionHandler:nil];
    };
    _webView.onExternalPayloadDrop = ^BOOL(NSDictionary *payload) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !payload) return NO;
        [s.delegate overlayDidReceiveDroppedPayload:payload];
        return YES;
    };
    _webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _webView.navigationDelegate = self;
    _webView.wantsLayer = YES;
    _webView.layer.cornerRadius = 16.0;
    _webView.layer.masksToBounds = YES;
    [_webView setValue:@NO forKey:@"drawsBackground"];
    [_glassView addSubview:_webView];

    NSString *uiDir = [[NSBundle mainBundle] pathForResource:@"ui" ofType:nil];
    if (!uiDir) uiDir = [projectHomeDir() stringByAppendingPathComponent:@"ui"];
    NSURL *overlayURL = [NSURL fileURLWithPath:[uiDir stringByAppendingPathComponent:@"overlay.html"]];
    [_webView loadFileURL:overlayURL allowingReadAccessToURL:[NSURL fileURLWithPath:uiDir]];
}

- (void)windowDidMove:(NSNotification *)notification {
    if (!_isProgrammaticMove && _panel && _panel.isVisible) {
        _hasCustomOrigin = YES;
        _customFrame = _panel.frame;
    }
}

- (NSRect)targetFrameForLayout:(NSString *)layout {
    NSSize sz = [self sizeForLayout:layout];
    NSScreen *screen = (_panel.screen ?: [NSScreen mainScreen]) ?: NSScreen.screens.firstObject;
    NSRect vf = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    NSRect frame = NSMakeRect(0, 0, sz.width, sz.height);

    if (_hasCustomOrigin) {
        BOOL anchorTop = (NSMidY(_customFrame) >= NSMidY(vf));
        frame.origin.x = NSMidX(_customFrame) - sz.width / 2.0;
        frame.origin.y = anchorTop ? (NSMaxY(_customFrame) - sz.height) : NSMinY(_customFrame);
        CGFloat minX = NSMinX(vf) + 12.0;
        CGFloat maxX = NSMaxX(vf) - sz.width - 12.0;
        CGFloat minY = NSMinY(vf) + 12.0;
        CGFloat maxY = NSMaxY(vf) - sz.height - 12.0;
        frame.origin.x = MIN(MAX(frame.origin.x, minX), MAX(minX, maxX));
        frame.origin.y = MIN(MAX(frame.origin.y, minY), MAX(minY, maxY));
        return frame;
    }

    NSString *pos = [[NSUserDefaults standardUserDefaults] stringForKey:kOverlayPosKey] ?: @"bottom";
    frame.origin = [pos isEqualToString:@"topRight"]
        ? NSMakePoint(NSMaxX(vf) - sz.width - 20, NSMaxY(vf) - sz.height - 16)
        : NSMakePoint(NSMidX(vf) - sz.width / 2.0, NSMinY(vf) + 32);
    return frame;
}

- (void)positionPanelForLayout:(NSString *)layout animate:(BOOL)animate {
    if (!_panel) return;
    _currentLayout = layout ?: @"classic";
    NSRect frame = [self targetFrameForLayout:_currentLayout];
    if (!_isProgrammaticMove && NSEqualRects(_panel.frame, frame)) {
        return;
    }
    BOOL reduceMotion = [NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion;
    NSUInteger mtok = ++_moveAnimToken;
    _isProgrammaticMove = YES;
    if (animate && !reduceMotion && _panel.isVisible) {
        __weak typeof(self) weakSelf = self;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.24;
            ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.22f :1.0f :0.36f :1.0f];
            [[self->_panel animator] setFrame:frame display:YES];
        } completionHandler:^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || mtok != s->_moveAnimToken) return;
            s->_isProgrammaticMove = NO;
            if (s->_hasCustomOrigin) s->_customFrame = s->_panel.frame;
            [s->_panel invalidateShadow];
        }];
    } else {
        [_panel setFrame:frame display:YES animate:NO];
        _isProgrammaticMove = NO;
        if (_hasCustomOrigin) _customFrame = _panel.frame;
        [_panel invalidateShadow];
    }
}

- (void)applyVibrancyState {
    if (!_panel) return;
    _panel.appearance = NSApp.appearance;
    if ([NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceTransparency) {
        _glassView.state = NSVisualEffectStateInactive;
    } else {
        _glassView.state = NSVisualEffectStateActive;
    }
}

static inline void runOnMainSyncOrAsync(dispatch_block_t block) {
    if ([NSThread isMainThread]) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

- (void)pushStatePayload:(NSDictionary *)payload {
    runOnMainSyncOrAsync(^{
        self->_pendingPayload = payload;
        if (!self->_webReady || !self->_webView) return;
        NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        if (!json) return;
        NSString *s = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
        [self->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenOverlayState && window.__kittenOverlayState(%@);", s] completionHandler:nil];
    });
}

- (void)pushChunk:(NSDictionary *)chunk {
    runOnMainSyncOrAsync(^{
        if (!self->_webReady || !self->_webView) {
            NSMutableDictionary *merged = [self->_pendingPayload mutableCopy] ?: [NSMutableDictionary dictionary];
            merged[@"chunk"] = chunk;
            if ([chunk[@"status"] isEqualToString:@"speaking"] || [chunk[@"status"] isEqualToString:@"preparing"]) {
                merged[@"speaking"] = @YES;
                merged[@"paused"] = @NO;
            } else if ([chunk[@"status"] isEqualToString:@"stopped"]) {
                merged[@"speaking"] = @NO;
                merged[@"paused"] = @YES;
            }
            self->_pendingPayload = merged;
            return;
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:chunk options:0 error:nil];
        if (!json) return;
        NSString *s = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
        [self->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenOverlayChunk && window.__kittenOverlayChunk(%@);", s] completionHandler:nil];
    });
}

- (void)showWithPayload:(NSDictionary *)payload animated:(BOOL)animated {
    runOnMainSyncOrAsync(^{
        self->_fadeToken++;
        [self ensurePanel];
        [self applyVibrancyState];
        BOOL alreadyShown = (self->_isShown && self->_panel.isVisible);
        BOOL wasOnScreen = self->_panel.isVisible;
        self->_isShown = YES;
        NSString *layout = payload[@"layout"] ?: ([[NSUserDefaults standardUserDefaults] stringForKey:kOverlayModeKey] ?: @"classic");
        [self positionPanelForLayout:layout animate:wasOnScreen];
        [self pushStatePayload:payload];
        if (alreadyShown) {
            // Stay rock-steady in place with zero re-fade or flicker (even during an ongoing fade-in).
            return;
        }
        BOOL reduceMotion = [NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion;
        if (animated && !reduceMotion) {
            if (!wasOnScreen) {
                self->_panel.alphaValue = 0.0;
                [self->_panel orderFrontRegardless];
            }
            NSUInteger tok = self->_fadeToken;
            __weak typeof(self) weakSelf = self;
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.18;
                ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.22f :1.0f :0.36f :1.0f];
                [[self->_panel animator] setAlphaValue:1.0];
            } completionHandler:^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || tok != s->_fadeToken) return;
                [s->_panel invalidateShadow];
            }];
        } else {
            self->_panel.alphaValue = 1.0;
            [self->_panel orderFrontRegardless];
            [self->_panel invalidateShadow];
        }
    });
}

- (void)refreshAppearanceWithTheme:(NSString *)theme mode:(NSString *)mode uiLang:(NSString *)uiLang layout:(NSString *)layout hideHairlines:(BOOL)hideHairlines readerFontSize:(NSString *)readerFontSize {
    runOnMainSyncOrAsync(^{
        if (!self->_panel) return;
        [self applyVibrancyState];
        NSString *targetLayout = layout.length > 0 ? layout : (self->_currentLayout ?: @"classic");
        if (self->_isShown || ![targetLayout isEqualToString:self->_currentLayout]) {
            [self positionPanelForLayout:targetLayout animate:self->_isShown];
        }
        NSDictionary *patch = @{
            @"theme": theme ?: @"smokyFire",
            @"mode": mode ?: @"dark",
            @"uiLang": uiLang ?: @"en",
            @"layout": targetLayout,
            @"hideHairlines": @(hideHairlines),
            @"readerFontSize": readerFontSize ?: @"md",
            @"reduceTransparency": @([NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceTransparency)
        };
        if (self->_webReady && self->_webView) {
            NSData *json = [NSJSONSerialization dataWithJSONObject:patch options:0 error:nil];
            if (json) {
                NSString *s = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
                [self->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenOverlayState && window.__kittenOverlayState(%@);", s] completionHandler:nil];
            }
        } else if (self->_pendingPayload) {
            NSMutableDictionary *merged = [self->_pendingPayload mutableCopy];
            [merged addEntriesFromDictionary:patch];
            self->_pendingPayload = merged;
        }
    });
}

- (void)hide {
    runOnMainSyncOrAsync(^{
        self->_isShown = NO;
        self->_fadeToken++;
        self->_moveAnimToken++;
        self->_isProgrammaticMove = NO;
        [self->_panel orderOut:nil];
        self->_panel.alphaValue = 1.0;
    });
}

- (void)fadeOut {
    runOnMainSyncOrAsync(^{
        if (!self->_panel || !self->_isShown) return;
        self->_isShown = NO;
        NSUInteger tok = ++self->_fadeToken;
        if ([NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion) {
            [self->_panel orderOut:nil];
            self->_panel.alphaValue = 1.0;
            return;
        }
        __weak typeof(self) weakSelf = self;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.30;
            ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [[self->_panel animator] setAlphaValue:0.0];
        } completionHandler:^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || tok != s->_fadeToken) return;
            [s->_panel orderOut:nil];
            s->_panel.alphaValue = 1.0;
        }];
    });
}

- (void)teardown {
    _isShown = NO;
    _fadeToken++;
    _moveAnimToken++;
    _isProgrammaticMove = NO;
    if (_webView) {
        [_webView.configuration.userContentController removeScriptMessageHandlerForName:@"kittenOverlay"];
        _webView.navigationDelegate = nil;
    }
    _panel.delegate = nil;
    [_panel orderOut:nil];
    [_panel close];
    _panel = nil;
    _webView = nil;
    _glassView = nil;
    _webReady = NO;
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    decisionHandler(navigationAction.request.URL.isFileURL ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *msg = message.body;
    NSString *action = msg[@"action"];

    if ([action isEqualToString:@"ready"]) {
        _webReady = YES;
        if (_pendingPayload) [self pushStatePayload:_pendingPayload];
        return;
    }
    if ([action isEqualToString:@"dragMetrics"]) {
        double hb = [msg[@"headerBottom"] doubleValue];
        double al = [msg[@"actionsLeft"] doubleValue];
        if (hb > 20.0) _dragHeaderBottom = (CGFloat)hb;
        if (al > 40.0) _dragActionsLeft = (CGFloat)al;
        NSDictionary *sr = [msg[@"speedRect"] isKindOfClass:[NSDictionary class]] ? msg[@"speedRect"] : nil;
        if (sr) {
            _dragSpeedRect = NSMakeRect([sr[@"x"] doubleValue], [sr[@"y"] doubleValue], [sr[@"w"] doubleValue], [sr[@"h"] doubleValue]);
        }
        return;
    }
    if ([action isEqualToString:@"setSpeed"]) {
        double spd = [msg[@"speed"] doubleValue];
        NSInteger cw = msg[@"currentWord"] ? [msg[@"currentWord"] integerValue] : -1;
        if (spd > 0.0) {
            double clamped = MIN(1.6, MAX(0.9, round(spd * 10.0) / 10.0));
            [self.delegate overlayDidChangeSpeed:clamped atWord:cw];
        }
        return;
    }
    if ([action isEqualToString:@"dropText"]) {
        NSString *txt = [msg[@"text"] isKindOfClass:[NSString class]] ? msg[@"text"] : @"";
        if (txt.length > 0) [self.delegate overlayDidReceiveDroppedText:txt];
        return;
    }
    if ([action isEqualToString:@"prepareClipboard"]) {
        [self.delegate overlayDidRequestPrepareClipboard];
        return;
    }
    if ([action isEqualToString:@"stop"]) {
        [self.delegate overlayDidRequestStopAtWord:[msg[@"wordIndex"] integerValue]];
        return;
    }
    if ([action isEqualToString:@"resume"]) {
        [self.delegate overlayDidRequestResumeFromWord:[msg[@"wordIndex"] integerValue]];
        return;
    }
    if ([action isEqualToString:@"seekWord"]) {
        [self.delegate overlayDidRequestSeekWord:[msg[@"wordIndex"] integerValue]];
        return;
    }
    if ([action isEqualToString:@"setBookmark"]) {
        NSInteger wi = [msg[@"wordIndex"] integerValue];
        NSInteger re = msg[@"rangeEnd"] ? [msg[@"rangeEnd"] integerValue] : wi;
        [self.delegate overlayDidSetBookmark:wi rangeEnd:re];
        return;
    }
    if ([action isEqualToString:@"reset"]) {
        [self.delegate overlayDidRequestReset];
        return;
    }
    if ([action isEqualToString:@"setLayout"]) {
        NSString *layout = [msg[@"layout"] isEqualToString:@"mini"] ? @"mini" : @"classic";
        [self positionPanelForLayout:layout animate:YES];
        [self.delegate overlayDidChangeMode:layout];
        return;
    }
    if ([action isEqualToString:@"close"]) {
        [self.delegate overlayDidRequestClose];
        return;
    }
    if ([action isEqualToString:@"showContextMenu"]) {
        [self.delegate overlayDidRequestContextMenu:msg inWebView:_webView];
        return;
    }
}

- (void)captureSnapshotToFile:(NSString *)path payload:(NSDictionary *)payload completion:(void (^)(void))done {
    [self ensurePanel];
    [self applyVibrancyState];
    NSString *layout = payload[@"layout"] ?: @"classic";
    [self positionPanelForLayout:layout animate:NO];
    [_panel orderFrontRegardless];
    [self waitReadyAttempts:25 thenRun:^{
        NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        NSString *s = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : @"{}";
        NSString *js = [NSString stringWithFormat:
            @"window.__kittenOverlayState && window.__kittenOverlayState(%@);"
             "void document.body.offsetHeight;"
             "document.getAnimations().forEach(a => { try { a.finish(); } catch (_) {} });", s];
        [self->_webView evaluateJavaScript:js completionHandler:^(id res, NSError *err) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
                [self->_webView takeSnapshotWithConfiguration:cfg completionHandler:^(NSImage *img, NSError *sErr) {
                    if (img) {
                        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:img.TIFFRepresentation];
                        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                        [png writeToFile:path atomically:YES];
                    }
                    if (done) done();
                }];
            });
        }];
    }];
}

- (void)waitReadyAttempts:(NSInteger)remaining thenRun:(void (^)(void))block {
    if (_webReady || remaining <= 0) {
        if (block) block();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self waitReadyAttempts:(remaining - 1) thenRun:block];
    });
}
@end

// MARK: - Main AppDelegate (WKWebView Shell + Native Services + Zero-Leak Update Engine)

@interface AppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, WKScriptMessageHandler, WKNavigationDelegate, OverlayActionDelegate, AVAudioRecorderDelegate, AVAudioPlayerDelegate>
- (void)speakText:(NSString *)text startWord:(NSInteger)startWord source:(NSString *)source overrideClone:(NSDictionary *)clone;
- (void)speakText:(NSString *)text overrideClone:(NSDictionary *)clone;
- (void)prepareTextForReading:(NSString *)text revealOverlay:(BOOL)revealOverlay switchToReadTab:(BOOL)switchToReadTab;
- (void)handleGlobalHotKeyId:(UInt32)hotKeyId;
@end

static OSStatus kittenGlobalHotKeyHandler(EventHandlerCallRef nextHandler, EventRef theEvent, void *userData) {
    EventHotKeyID hkID = {0, 0};
    if (GetEventParameter(theEvent, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hkID), NULL, &hkID) != noErr) {
        return eventNotHandledErr;
    }
    AppDelegate *delegate = (__bridge AppDelegate *)userData;
    UInt32 hid = hkID.id;
    dispatch_async(dispatch_get_main_queue(), ^{
        [delegate handleGlobalHotKeyId:hid];
    });
    return noErr;
}

@interface KittenServiceProvider : NSObject
@property (weak) AppDelegate *appDelegate;
- (void)readSelectedText:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error;
- (void)prepareSelectedText:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error;
@end

@implementation KittenServiceProvider
- (void)readSelectedText:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error {
    NSString *text = extractTextFromPasteboard(pboard);
    if (text.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.appDelegate speakText:text startWord:0 source:@"service" overrideClone:nil];
    });
}
- (void)prepareSelectedText:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error {
    NSString *text = extractTextFromPasteboard(pboard);
    if (text.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.appDelegate prepareTextForReading:text revealOverlay:YES switchToReadTab:YES];
    });
}
@end

@implementation AppDelegate {
    KittenServiceProvider *_provider;
    FloatingOverlayController *_overlay;
    NSStatusItem *_statusItem;
    NSMenuItem *_statusToggleItem;
    NSWindow *_window;
    KittenWebView *_webView;
    BOOL _webReady;
    NSURL *_pendingOpenURL;
    BOOL _guideModalOpen;
    EventHandlerRef _hotKeyHandlerRef;
    EventHotKeyRef _hotKeyPrepareRef;
    EventHotKeyRef _hotKeyToggleSpeakRef;
    NSInteger _lastConsumedPasteboardChangeCount;
    BOOL _capturingSelection;
    BOOL _lastAccessibilityGranted;

    NSString *_pendingAudioPath;
    BOOL _pendingAudioIsRecorded;
    double _pendingAudioDuration;
    BOOL _pendingAudioPlaying;
    NSDictionary *_pendingAudioQuality;
    BOOL _isRecording;
    BOOL _micAuthPending;
    BOOL _micDenied;
    NSString *_recordingPath;
    AVAudioRecorder *_micRecorder;
    AVAudioPlayer *_samplePlayer;
    KittenAudioStreamer *_audioStreamer;
    NSTimer *_recTimer;
    NSString *_downloadingModelId;
    NSTask *_downloadTask;
    NSUInteger _downloadGen;
    BOOL _downloadCancelled;
    NSDictionary *_downloadProgress;
    NSString *_statusText;
    BOOL _warmingUp;
    BOOL _engineProbing;
    BOOL _busy;
    BOOL _speaking;
    BOOL _paused;
    BOOL _prepared;
    BOOL _statusError;
    NSUInteger _speakGeneration;

    NSString *_sessionText;
    NSString *_sessionSource;
    NSDictionary *_sessionClone;
    NSInteger _bookmarkWord;
    NSInteger _bookmarkRangeEnd;
    NSUInteger _chunkSeq;
    NSString *_overlayVoice;
    NSString *_overlayModel;
    double _overlaySpeed;
    NSTimer *_overlayAutoHideTimer;
    NSTimer *_speedRestartTimer;
    NSInteger _speedRestartAnchorWord;
    NSTask *_previewTask;
    BOOL _inPreview;
    BOOL _previewShowsSample;
    BOOL _overlayDismissedByUser;
    BOOL _overlayShownInSession;
    BOOL _stayAfterEndActive;
    NSDictionary *_lastLiveChunk;
    CFTimeInterval _lastLiveChunkTime;
    dispatch_queue_t _controlQueue;

    NSString *_installedKittenML;
    NSString *_pythonVersion;
    NSMutableDictionary *_updateState;
    NSDictionary *_engineStatus;

    dispatch_source_t _stateWatcher;
    int _stateDirFD;
    ino_t _lastStateIno;
    long _lastStateMtimeSec;
    long _lastStateMtimeNsec;
    NSURLSession *_urlSession;

    // Document / Chapter / URL Import State (Phase B)
    NSString *_docKey;
    NSString *_docTitle;
    NSArray<NSDictionary *> *_docChapters;
    NSInteger _docChapterIdx;
    NSUInteger _importGeneration;
    NSTask *_importTask;
}

#pragma mark - Preferences

- (NSArray<NSDictionary *> *)customModels { return [[NSUserDefaults standardUserDefaults] arrayForKey:kCustomModelsKey] ?: @[]; }
- (NSArray<NSDictionary *> *)allModels {
    NSMutableArray *all = [builtInModels() mutableCopy];
    [all addObjectsFromArray:[self customModels]];
    return all;
}
- (NSString *)selectedModelId { return [[NSUserDefaults standardUserDefaults] stringForKey:kModelIdKey] ?: @"KittenML/kitten-tts-2-nano"; }
- (NSString *)selectedSpeechLang { return [[NSUserDefaults standardUserDefaults] stringForKey:kSpeechLangKey] ?: @"en"; }
- (NSString *)selectedVoice { return [[NSUserDefaults standardUserDefaults] stringForKey:kVoiceKey] ?: @"Eleanor"; }
- (double)selectedSpeed {
    double s = [[NSUserDefaults standardUserDefaults] doubleForKey:kSpeedKey];
    if (s <= 0.0) return 1.1;
    return MIN(1.6, MAX(0.9, round(s * 10.0) / 10.0));
}
- (NSString *)selectedSentencePause {
    NSString *p = [[NSUserDefaults standardUserDefaults] stringForKey:kSentencePauseKey];
    if ([p isEqualToString:@"tight"] || [p isEqualToString:@"relaxed"] || [p isEqualToString:@"natural"]) return p;
    return @"natural";
}
- (NSInteger)sentencePauseMilliseconds {
    NSString *p = [self selectedSentencePause];
    if ([p isEqualToString:@"tight"]) return 0;
    if ([p isEqualToString:@"relaxed"]) return 400;
    return 180;
}
- (BOOL)modelNormalizeEnabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kModelNormalizeKey];
}
- (NSString *)selectedQualityForModel:(NSString *)modelId lang:(NSString *)speechLang {
    NSDictionary *profile = qualityProfileForModel(modelId, speechLang);
    NSString *fallback = profile[@"default"] ?: @"standard";
    NSArray<NSDictionary *> *opts = profile[@"options"];
    NSString *repo = backingRepoIdForModel(modelId);
    NSDictionary *savedMap = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kModelQualityMapKey];
    NSString *saved = [savedMap[repo] isKindOfClass:[NSString class]] ? savedMap[repo] : nil;
    if (saved.length > 0) {
        for (NSDictionary *o in opts) {
            if ([o[@"id"] isEqualToString:saved]) return saved;
        }
    }
    return fallback;
}
- (NSString *)selectedIdleTtlMode {
    NSString *m = [[NSUserDefaults standardUserDefaults] stringForKey:kIdleTtlKey];
    if ([m isEqualToString:@"60"] || [m isEqualToString:@"300"] || [m isEqualToString:@"auto"]) return m;
    return @"auto";
}
- (NSInteger)idleTtlSecondsValue {
    NSString *m = [self selectedIdleTtlMode];
    if ([m isEqualToString:@"60"]) return 60;
    if ([m isEqualToString:@"300"]) return 300;
    return -1;
}
- (void)applyIdleTtlToDaemon:(void (^)(void))done {
    NSString *arg = [NSString stringWithFormat:@"%ld", (long)[self idleTtlSecondsValue]];
    [self runKittenArgs:@[@"--set-idle-ttl", arg] stdinText:nil completion:^(int code, NSString *err) {
        (void)code; (void)err;
        [self probeEngineStatus:^(NSDictionary *status) {
            (void)status;
            if (done) done();
        }];
    }];
}
- (NSString *)selectedExportFormat {
    NSString *f = [[NSUserDefaults standardUserDefaults] stringForKey:kExportFormatKey];
    if ([f isEqualToString:@"wav16"] || [f isEqualToString:@"wav24"]) return f;
    return @"m4a";
}
- (BOOL)exportLufsEnabled {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return ([d objectForKey:kExportLufsKey] == nil) ? YES : [d boolForKey:kExportLufsKey];
}
- (void)saveReadingPositionForCurrentDoc {
    if (_docKey.length == 0) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *map = [([d dictionaryForKey:kDocPositionsKey] ?: @{}) mutableCopy];
    map[_docKey] = @{
        @"chapter": @(MAX(0, _docChapterIdx)),
        @"word": @(MAX(0, _bookmarkWord)),
        @"ts": @([[NSDate date] timeIntervalSince1970])
    };
    if (map.count > 60) {
        NSArray<NSString *> *sorted = [map keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [@([b[@"ts"] doubleValue]) compare:@([a[@"ts"] doubleValue])];
        }];
        for (NSUInteger i = 60; i < sorted.count; i++) [map removeObjectForKey:sorted[i]];
    }
    [d setObject:map forKey:kDocPositionsKey];
}
- (NSDictionary *)savedReadingPositionForDocKey:(NSString *)key {
    if (key.length == 0) return nil;
    NSDictionary *map = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kDocPositionsKey];
    id entry = map[key];
    return [entry isKindOfClass:[NSDictionary class]] ? entry : nil;
}

- (NSString *)selectedReaderFontSize {
    NSString *fs = [[NSUserDefaults standardUserDefaults] stringForKey:kReaderFontSizeKey];
    if ([fs isEqualToString:@"sm"] || [fs isEqualToString:@"md"] || [fs isEqualToString:@"lg"] || [fs isEqualToString:@"xl"]) return fs;
    return @"md";
}
- (NSString *)selectedOverlayVisibility {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *v = [d stringForKey:kOverlayVisKey];
    if ([v isEqualToString:@"always"] || [v isEqualToString:@"off"] || [v isEqualToString:@"background"]) return v;
    if ([d objectForKey:kOverlayOnKey] != nil && ![d boolForKey:kOverlayOnKey]) return @"off";
    return @"background";
}
- (NSString *)selectedOverlayAfterEnd {
    NSString *e = [[NSUserDefaults standardUserDefaults] stringForKey:kOverlayEndKey];
    return [e isEqualToString:@"stay"] ? @"stay" : @"fade";
}
- (BOOL)isMainWindowFrontmost {
    return ([NSApp isActive] && _window != nil && _window.isVisible && !_window.isMiniaturized);
}
- (BOOL)shouldShowOverlayNow {
    NSString *vis = [self selectedOverlayVisibility];
    if ([vis isEqualToString:@"off"]) return NO;
    if ([vis isEqualToString:@"always"]) return YES;
    return ![self isMainWindowFrontmost];
}
- (NSDictionary *)currentSyncedChunkForOverlay {
    if (!_speaking || !_lastLiveChunk) return nil;
    NSMutableDictionary *c = [_lastLiveChunk mutableCopy];
    if ([c[@"status"] isEqualToString:@"speaking"]) {
        NSInteger elapsed = (NSInteger)MAX(0.0, (CACurrentMediaTime() - _lastLiveChunkTime) * 1000.0);
        c[@"elapsedMs"] = @(elapsed);
    }
    _chunkSeq++;
    c[@"seq"] = @(_chunkSeq);
    return c;
}
- (void)updateOverlayVisibilityForWindowState {
    if (_inPreview) return;
    if (![self shouldShowOverlayNow]) {
        _stayAfterEndActive = NO;
        if (_overlay.isVisible) [_overlay fadeOut];
        return;
    }
    if (_speaking || _paused || _stayAfterEndActive) {
        if (_overlay.isVisible) {
            _overlayShownInSession = YES;
            return;
        }
        _overlayShownInSession = YES;
        NSDictionary *syncChunk = _speaking ? [self currentSyncedChunkForOverlay] : nil;
        [_overlay showWithPayload:[self overlayPayloadWithChunk:syncChunk] animated:YES];
    } else if (_overlay.isVisible) {
        [_overlay fadeOut];
    }
}
- (BOOL)autoUpdateEnabled {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return ([d objectForKey:kAutoUpdateKey] == nil) ? YES : [d boolForKey:kAutoUpdateKey];
}
- (BOOL)hideHairlines {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kHideHairlinesKey];
}
- (NSArray<NSDictionary *> *)clonedVoices { return [[NSUserDefaults standardUserDefaults] arrayForKey:kClonedVoicesKey] ?: @[]; }
- (NSDictionary *)activeClonedVoice {
    NSString *cid = [[NSUserDefaults standardUserDefaults] stringForKey:kActiveCloneIdKey];
    if (cid.length == 0) return nil;
    for (NSDictionary *c in [self clonedVoices]) {
        if ([c[@"id"] isEqualToString:cid]) return c;
    }
    return nil;
}
- (NSDictionary *)modelInfoForId:(NSString *)mid {
    for (NSDictionary *m in [self allModels]) {
        if ([m[@"id"] isEqualToString:mid]) return m;
    }
    return nil;
}
- (NSDictionary *)currentModelInfo {
    return [self modelInfoForId:[self selectedModelId]] ?: builtInModels()[0];
}
- (NSString *)activeDisplayModelName {
    NSDictionary *clone = [self activeClonedVoice];
    if (clone) return [NSString stringWithFormat:@"Custom · %@", clone[@"name"] ?: @""];
    return [self currentModelInfo][@"name"] ?: @"KittenML/kitten-tts-2-nano";
}
- (void)syncReadyStatusIfIdle {
    if (_busy || _speaking) return;
    _statusError = NO;
    _statusText = [NSString stringWithFormat:L(@"Bereit · %@ (lokal)", @"Ready · %@ (local)"), [self activeDisplayModelName]];
}

- (NSString *)selectedOverlayMode {
    NSString *m = [[NSUserDefaults standardUserDefaults] stringForKey:kOverlayModeKey];
    return [m isEqualToString:@"mini"] ? @"mini" : @"classic";
}
- (NSString *)resolvedAppearanceMode {
    NSString *mode = [[NSUserDefaults standardUserDefaults] stringForKey:kAppearanceKey] ?: @"dark";
    if ([mode isEqualToString:@"light"] || [mode isEqualToString:@"dark"]) return mode;
    return [self isSystemDark] ? @"dark" : @"light";
}
- (void)syncThemedAppIcon {
    NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey:kThemeKey] ?: @"smokyFire";
    NSString *mode = [self resolvedAppearanceMode];
    NSApp.applicationIconImage = createThemedKittenAppIcon(theme, mode);
}

- (void)syncOverlayAppearance {
    NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey:kThemeKey] ?: @"smokyFire";
    NSString *mode = [self resolvedAppearanceMode];
    [self syncThemedAppIcon];
    [_overlay refreshAppearanceWithTheme:theme
                                    mode:mode
                                  uiLang:(isEnglishUI() ? @"en" : @"de")
                                  layout:[self selectedOverlayMode]
                           hideHairlines:[self hideHairlines]
                          readerFontSize:[self selectedReaderFontSize]];
}

- (void)applyAppearance {
    NSString *mode = [[NSUserDefaults standardUserDefaults] stringForKey:kAppearanceKey] ?: @"dark";
    if ([mode isEqualToString:@"light"]) {
        NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    } else if ([mode isEqualToString:@"dark"]) {
        NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    } else {
        NSApp.appearance = nil;
    }
    [self syncOverlayAppearance];
}

- (BOOL)isSystemDark {
    NSAppearance *ap = NSApp.effectiveAppearance ?: [NSAppearance currentDrawingAppearance];
    return ([ap bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua);
}

#pragma mark - State Push to WKWebView

- (void)pushState {
    NSString *curMid = [self selectedModelId];
    NSDictionary *activeClone = [self activeClonedVoice];
    BOOL hasClone = (activeClone != nil);
    NSString *effectiveLangModel = hasClone ? kCustomCloneModelId : curMid;
    NSArray<NSDictionary<NSString *, NSString *> *> *supportedLanguages = languagesForModel(effectiveLangModel);
    NSString *rawLang = [self selectedSpeechLang];
    NSString *curLang = clampedLanguageCode(rawLang, supportedLanguages);
    if (![curLang isEqualToString:rawLang]) {
        [[NSUserDefaults standardUserDefaults] setObject:curLang forKey:kSpeechLangKey];
    }
    NSArray<NSString *> *voices = voicesForModelAndLang(effectiveLangModel, curLang);
    NSString *curVoice = [self selectedVoice];
    if (![voices containsObject:curVoice] && voices.count > 0) {
        curVoice = voices[0];
        [[NSUserDefaults standardUserDefaults] setObject:curVoice forKey:kVoiceKey];
    }
    if (!_webReady || !_webView) return;

    NSMutableArray *modelsPayload = [NSMutableArray array];
    for (NSDictionary *m in [self allModels]) {
        NSString *mid = m[@"id"];
        BOOL isCustom = [mid isEqualToString:kCustomCloneModelId];
        BOOL active = isCustom ? ([curMid isEqualToString:kCustomCloneModelId] || hasClone)
                               : (!hasClone && [mid isEqualToString:curMid]);
        BOOL cached = isModelCachedLocally(mid);
        NSString *sz = cached ? (cachedSizeLabelForModel(mid) ?: @"") : @"";
        BOOL isHF = (hfCacheDirForRepo(backingRepoIdForModel(mid)) != nil);
        BOOL bundled = [m[@"bundled"] boolValue] && (bundledNanoDir() != nil);
        [modelsPayload addObject:@{
            @"id": mid,
            @"name": m[@"name"],
            @"short": m[@"short"],
            @"subDE": m[@"subDE"],
            @"subEN": m[@"subEN"],
            @"downloadMB": m[@"downloadMB"] ?: @0,
            @"builtin": m[@"builtin"],
            @"bundled": @(bundled),
            @"active": @(active),
            @"cached": @(cached),
            @"sizeLabel": sz,
            @"isHF": @(isHF)
        }];
    }

    unsigned long long cacheBytes = totalDownloadedCacheBytes([self customModels]);
    NSString *cacheLabel = formatBytesCompact(cacheBytes);

    NSMutableArray *clonesPayload = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSDictionary *c in [self clonedVoices]) {
        NSString *ap = c[@"audioPath"] ?: @"";
        BOOL missing = (ap.length == 0 || ![fm fileExistsAtPath:ap]);
        BOOL recorded = isOwnedVoiceSamplePath(ap);
        double durSec = (!missing && recorded) ? audioFileDurationSeconds(ap) : 0.0;
        BOOL refCached = (!missing) && isVoiceSampleRefCached(ap, [self modelNormalizeEnabled]);
        [clonesPayload addObject:@{
            @"id": c[@"id"] ?: @"",
            @"name": c[@"name"] ?: @"",
            @"audioPath": ap,
            @"fileName": [ap lastPathComponent],
            @"isRecorded": @(recorded),
            @"durationSec": @(durSec),
            @"missing": @(missing),
            @"refCached": @(refCached)
        }];
    }

    NSDictionary *qualProfile = qualityProfileForModel(curMid, curLang);
    NSString *curQuality = [self selectedQualityForModel:curMid lang:curLang];

    NSDictionary *payload = @{
        @"uiLang": isEnglishUI() ? @"en" : @"de",
        @"theme": [[NSUserDefaults standardUserDefaults] stringForKey:kThemeKey] ?: @"smokyFire",
        @"appearance": [[NSUserDefaults standardUserDefaults] stringForKey:kAppearanceKey] ?: @"dark",
        @"hideHairlines": @([self hideHairlines]),
        @"sentencePause": [self selectedSentencePause],
        @"modelQuality": curQuality,
        @"modelQualityOptions": qualProfile[@"options"] ?: @[],
        @"modelQualityHintDE": qualProfile[@"hintDE"] ?: @"",
        @"modelQualityHintEN": qualProfile[@"hintEN"] ?: @"",
        @"modelNormalize": @([self modelNormalizeEnabled]),
        @"idleTtlMode": [self selectedIdleTtlMode],
        @"readerFontSize": [self selectedReaderFontSize],
        @"exportFormat": [self selectedExportFormat],
        @"exportLufs": @([self exportLufsEnabled]),
        @"docTitle": _docTitle ?: @"",
        @"docChapters": ({
            NSMutableArray *chs = [NSMutableArray array];
            for (NSDictionary *ch in (_docChapters ?: @[])) {
                [chs addObject:(ch[@"title"] ?: @"")];
            }
            chs;
        }),
        @"docChapterIdx": @(_docChapterIdx),
        @"systemDark": @([self isSystemDark]),
        @"autoUpdateCheck": @([self autoUpdateEnabled]),
        @"overlayVisibility": [self selectedOverlayVisibility],
        @"overlayMode": [self selectedOverlayMode],
        @"overlayPos": [[NSUserDefaults standardUserDefaults] stringForKey:kOverlayPosKey] ?: @"bottom",
        @"overlayAfterEnd": [self selectedOverlayAfterEnd],
        @"selectedModelId": curMid,
        @"speechLang": curLang,
        @"languages": supportedLanguages,
        @"selectedVoice": curVoice,
        @"speed": @([self selectedSpeed]),
        @"activeCloneId": activeClone ? activeClone[@"id"] : @"",
        @"models": modelsPayload,
        @"cacheTotalBytes": @(cacheBytes),
        @"cacheTotalLabel": cacheLabel ?: @"",
        @"voices": voices,
        @"clonedVoices": clonesPayload,
        @"pendingAudioPath": _pendingAudioPath ?: @"",
        @"pendingAudioIsRecorded": @(_pendingAudioIsRecorded),
        @"pendingAudioDuration": @(_pendingAudioDuration),
        @"pendingAudioPlaying": @(_pendingAudioPlaying),
        @"pendingAudioQuality": _pendingAudioQuality ?: [NSNull null],
        @"isRecording": @(_isRecording),
        @"micDenied": @(_micDenied),
        @"downloadingModelId": _downloadingModelId ?: @"",
        @"downloadProgress": _downloadProgress ?: [NSNull null],
        @"statusText": _statusText ?: @"",
        @"warmingUp": @(_warmingUp),
        @"engineProbing": @(_engineProbing),
        @"busy": @(_busy),
        @"speaking": @(_speaking),
        @"error": @(_statusError),
        @"shortcuts": @{
            @"toggleCode": @([self toggleHotKeyCode]),
            @"toggleMods": dictFromCarbonMods([self toggleHotKeyMods]),
            @"toggleLabel": [self toggleHotKeyLabel],
            @"prepareCode": @([self prepareHotKeyCode]),
            @"prepareMods": dictFromCarbonMods([self prepareHotKeyMods]),
            @"prepareLabel": [self prepareHotKeyLabel],
            @"accessibilityGranted": @(AXIsProcessTrusted())
        },
        @"versions": @{
            @"app": kAppVersion,
            @"kittenml": _installedKittenML ?: @"0.9.8",
            @"python": _pythonVersion ?: @"3.12",
            @"rust": [NSString stringWithFormat:@"kitten-read %@ (arm64)", kAppVersion]
        },
        @"engine": _engineStatus ?: @{
            @"mode": @"ready",
            @"engineType": @"pure-mlx",
            @"source": @"bundled",
            @"hardware": @{
                @"appleSilicon": @YES,
                @"ramGB": @((NSUInteger)llround((double)NSProcessInfo.processInfo.physicalMemory / (1024.0 * 1024.0 * 1024.0))),
                @"modelEstimates": nativeDefaultModelEstimates()
            },
            @"mlxAvailable": @YES,
            @"ternaryReady": @YES
        },
        @"update": [_updateState copy] ?: @{}
    };

    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!jsonData) return;
    NSString *jsonStr = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__kittenState && window.__kittenState(%@);", jsonStr];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (void)pushFeedback:(NSString *)target text:(NSString *)text level:(NSString *)level {
    if (!_webReady || !_webView) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:@[target, text ?: @"", level ?: @""] options:0 error:nil];
    if (!d) return;
    NSString *arr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"(function(a){window.__kittenFeedback && window.__kittenFeedback(a[0],a[1],a[2]);})(%@);", arr];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (void)pushFeedback:(NSString *)target text:(NSString *)text isError:(BOOL)isErr {
    [self pushFeedback:target text:text level:(isErr ? @"error" : @"")];
}

- (void)clearInputs:(NSArray<NSString *> *)ids {
    if (!_webReady || !_webView || ids.count == 0) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:ids options:0 error:nil];
    if (!d) return;
    NSString *arr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__kittenClearInputs && window.__kittenClearInputs(%@);", arr];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

#pragma mark - Native Microphone Recorder & Sample Preview (Bereich 3)

- (void)pushRecMeterRecording:(BOOL)recording elapsed:(double)elapsed level:(double)level {
    if (!_webReady || !_webView) return;
    NSDictionary *payload = @{
        @"recording": @(recording),
        @"elapsedSec": @(elapsed),
        @"maxSec": @(30.0),
        @"level": @(MAX(0.0, MIN(1.0, level)))
    };
    NSData *d = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!d) return;
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__kittenRecMeter && window.__kittenRecMeter(%@);", s];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (void)cleanupUnsavedRecordingFile {
    if (_pendingAudioIsRecorded && _pendingAudioPath.length > 0 && isOwnedVoiceSamplePath(_pendingAudioPath)) {
        [[NSFileManager defaultManager] removeItemAtPath:_pendingAudioPath error:nil];
    }
    _pendingAudioIsRecorded = NO;
}

- (void)stopPendingSamplePlayback {
    if (_samplePlayer) {
        _samplePlayer.delegate = nil;
        [_samplePlayer stop];
        _samplePlayer = nil;
    }
    _pendingAudioPlaying = NO;
}

- (void)togglePreviewPendingAudio {
    if (_pendingAudioPlaying) {
        [self stopPendingSamplePlayback];
        [self pushState];
        return;
    }
    if (_isRecording || _pendingAudioPath.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:_pendingAudioPath]) {
        return;
    }
    if (_speaking) [self stopSpeakingAtWord:-1];
    NSError *err = nil;
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:_pendingAudioPath] error:&err];
    if (!player || err) {
        [self pushFeedback:@"clone-feedback" text:L(@"Audio-Sample konnte nicht abgespielt werden.", @"Could not play audio sample.") isError:YES];
        return;
    }
    player.delegate = self;
    [player prepareToPlay];
    if (![player play]) {
        [self pushFeedback:@"clone-feedback" text:L(@"Audio-Wiedergabe konnte nicht gestartet werden.", @"Could not start audio playback.") isError:YES];
        return;
    }
    _samplePlayer = player;
    _pendingAudioPlaying = YES;
    [self pushState];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (player == self->_samplePlayer) {
            self->_samplePlayer.delegate = nil;
            self->_samplePlayer = nil;
            self->_pendingAudioPlaying = NO;
            [self pushState];
        }
    });
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (player == self->_samplePlayer) {
            [self stopPendingSamplePlayback];
            [self pushFeedback:@"clone-feedback" text:L(@"Audio-Sample konnte nicht dekodiert werden.", @"Could not decode audio sample.") isError:YES];
            [self pushState];
        }
    });
}

- (void)reportMicPermissionDenied {
    _micDenied = YES;
    _isRecording = NO;
    [self pushRecMeterRecording:NO elapsed:0.0 level:0.0];
    [self pushFeedback:@"clone-feedback"
                  text:L(@"Mikrofonzugriff verweigert. Aktiviere KittenReader unter Systemeinstellungen → Datenschutz & Sicherheit → Mikrofon.",
                         @"Microphone access denied. Enable KittenReader in System Settings → Privacy & Security → Microphone.")
               isError:YES];
    [self pushState];
}

- (void)startMicRecording {
    if (_isRecording) {
        [self stopMicRecording];
        return;
    }
    if (_micAuthPending) return;
    [self stopPendingSamplePlayback];
    if (_speaking) [self stopSpeakingAtWord:-1];

    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    if (st == AVAuthorizationStatusAuthorized) {
        _micDenied = NO;
        [self beginAudioRecordingNow];
    } else if (st == AVAuthorizationStatusNotDetermined) {
        _micAuthPending = YES;
        __weak typeof(self) weakSelf = self;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_micAuthPending = NO;
                if (granted) {
                    s->_micDenied = NO;
                    [s beginAudioRecordingNow];
                } else {
                    [s reportMicPermissionDenied];
                }
            });
        }];
    } else {
        [self reportMicPermissionDenied];
    }
}

- (void)beginAudioRecordingNow {
    if (_isRecording) return;
    [self stopPendingSamplePlayback];
    if (_speaking) [self stopSpeakingAtWord:-1];
    [self cleanupUnsavedRecordingFile];
    _pendingAudioPath = nil;
    _pendingAudioDuration = 0.0;

    NSString *fname = [NSString stringWithFormat:@"sample_%@.wav", [[NSUUID UUID] UUIDString]];
    NSString *path = [voicesStorageDir() stringByAppendingPathComponent:fname];
    NSDictionary *settings = @{
        AVFormatIDKey: @(kAudioFormatLinearPCM),
        AVSampleRateKey: @24000.0,
        AVNumberOfChannelsKey: @1,
        AVLinearPCMBitDepthKey: @16,
        AVLinearPCMIsBigEndianKey: @NO,
        AVLinearPCMIsFloatKey: @NO
    };

    NSError *err = nil;
    AVAudioRecorder *rec = [[AVAudioRecorder alloc] initWithURL:[NSURL fileURLWithPath:path] settings:settings error:&err];
    if (!rec || err) {
        [self pushFeedback:@"clone-feedback"
                      text:L(@"Mikrofon-Aufnahme konnte nicht initialisiert werden.", @"Could not initialize microphone recorder.")
                   isError:YES];
        [self pushState];
        return;
    }
    rec.delegate = self;
    rec.meteringEnabled = YES;
    if (![rec prepareToRecord] || ![rec recordForDuration:30.0]) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        [self pushFeedback:@"clone-feedback"
                      text:L(@"Kein aktives Mikrofon gefunden oder Aufnahme blockiert.", @"No active microphone found or recording blocked.")
                   isError:YES];
        [self pushState];
        return;
    }

    _micRecorder = rec;
    _recordingPath = path;
    _isRecording = YES;
    [self pushFeedback:@"clone-feedback" text:@"" isError:NO];
    [self pushState];
    [self pushRecMeterRecording:YES elapsed:0.0 level:0.06];

    [_recTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _recTimer = [NSTimer scheduledTimerWithTimeInterval:0.06 repeats:YES block:^(NSTimer *t) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_isRecording || !s->_micRecorder) {
            [t invalidate];
            return;
        }
        [s->_micRecorder updateMeters];
        double elapsed = s->_micRecorder.currentTime;
        float db = [s->_micRecorder averagePowerForChannel:0];
        double norm = (db + 52.0) / 46.0;
        if (norm < 0.0) norm = 0.0;
        if (norm > 1.0) norm = 1.0;
        [s pushRecMeterRecording:YES elapsed:MIN(30.0, elapsed) level:norm];
        if (!s->_micRecorder.isRecording || elapsed >= 30.0) {
            [s finishMicRecordingWithDuration:MIN(30.0, elapsed)];
        }
    }];
}

- (void)stopMicRecording {
    if (!_isRecording || !_micRecorder) return;
    double elapsed = _micRecorder.currentTime;
    [_recTimer invalidate];
    _recTimer = nil;
    _micRecorder.delegate = nil;
    [_micRecorder stop];
    _micRecorder = nil;
    [self finishMicRecordingWithDuration:elapsed];
}

- (void)finishMicRecordingWithDuration:(double)elapsed {
    if (!_isRecording) return;
    [_recTimer invalidate];
    _recTimer = nil;
    _isRecording = NO;
    if (_micRecorder) {
        _micRecorder.delegate = nil;
        if (_micRecorder.isRecording) [_micRecorder stop];
        _micRecorder = nil;
    }
    [self pushRecMeterRecording:NO elapsed:0.0 level:0.0];

    NSString *path = _recordingPath;
    _recordingPath = nil;
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        _pendingAudioPath = nil;
        _pendingAudioIsRecorded = NO;
        _pendingAudioDuration = 0.0;
        _pendingAudioQuality = nil;
        [self pushFeedback:@"clone-feedback"
                      text:L(@"Aufnahme fehlgeschlagen · bitte erneut versuchen.", @"Recording failed · please try again.")
                   isError:YES];
        [self pushState];
        return;
    }

    NSDictionary *q = analyzeVoiceSampleQuality(path);
    double dur = [q[@"durationSec"] doubleValue];
    if (dur <= 0.0) dur = elapsed;
    _pendingAudioPath = path;
    _pendingAudioIsRecorded = YES;
    _pendingAudioDuration = dur;
    _pendingAudioQuality = q;
    NSString *st = q[@"state"] ?: @"ok";
    NSString *msgText = isEnglishUI() ? (q[@"reasonEN"] ?: @"") : (q[@"reasonDE"] ?: @"");
    NSString *lvl = [st isEqualToString:@"invalid"] ? @"error" : ([st isEqualToString:@"warn"] ? @"warn" : @"");
    [self pushFeedback:@"clone-feedback" text:msgText level:lvl];
    [self pushState];
}

- (void)audioRecorderDidFinishRecording:(AVAudioRecorder *)recorder successfully:(BOOL)flag {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (recorder == self->_micRecorder && self->_isRecording) {
            [self finishMicRecordingWithDuration:(flag ? 30.0 : 0.0)];
        }
    });
}

- (void)audioRecorderEncodeErrorDidOccur:(AVAudioRecorder *)recorder error:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (recorder == self->_micRecorder && self->_isRecording) {
            [self finishMicRecordingWithDuration:0.0];
        }
    });
}

- (void)discardPendingAudio {
    [self stopPendingSamplePlayback];
    [self cleanupUnsavedRecordingFile];
    _pendingAudioPath = nil;
    _pendingAudioDuration = 0.0;
    _pendingAudioQuality = nil;
    [self pushFeedback:@"clone-feedback" text:@"" level:@""];
    [self pushState];
}

#pragma mark - Versions & Daily Auto-Update / Zero-Leak Manual Install

- (void)probeEngineStatus:(void (^)(NSDictionary *status))done {
    if (!_engineStatus && !_engineProbing) {
        _engineProbing = YES;
        [self pushState];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSTask *t = [[NSTask alloc] init];
        t.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        t.arguments = @[@"--engine-status"];
        NSPipe *out = [NSPipe pipe];
        t.standardOutput = out;
        t.standardError = [NSFileHandle fileHandleWithNullDevice];
        NSDictionary *parsed = nil;
        if ([t launchAndReturnError:nil]) {
            NSData *data = [out.fileHandleForReading readDataToEndOfFile];
            [t waitUntilExit];
            if (t.terminationStatus == 0 && data.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) parsed = obj;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_engineProbing = NO;
            if (parsed) self->_engineStatus = parsed;
            [self pushState];
            if (done) done(self->_engineStatus);
        });
    });
}

- (void)probeInstalledVersions:(void (^)(void))done {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSTask *t = [[NSTask alloc] init];
        t.executableURL = [NSURL fileURLWithPath:venvPythonPath()];
        t.arguments = @[@"-B", @"-c", @"import kittenml, sys; print(kittenml.__version__ + '|' + sys.version.split()[0])"];
        NSPipe *out = [NSPipe pipe];
        t.standardOutput = out;
        t.standardError = [NSFileHandle fileHandleWithNullDevice];
        if ([t launchAndReturnError:nil]) {
            NSData *data = [out.fileHandleForReading readDataToEndOfFile];
            [t waitUntilExit];
            NSString *s = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @""
                           stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSArray *parts = [s componentsSeparatedByString:@"|"];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (parts.count >= 1 && [parts[0] length] > 0) self->_installedKittenML = parts[0];
                if (parts.count >= 2 && [parts[1] length] > 0) self->_pythonVersion = parts[1];
                self->_updateState[@"currentVersion"] = self->_installedKittenML ?: @"0.9.8";
                [self hydrateCachedUpdateState];
                if (done) done();
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [self hydrateCachedUpdateState]; if (done) done(); });
    });
}

- (void)hydrateCachedUpdateState {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSTimeInterval last = [d doubleForKey:kLastUpdateTsKey];
    NSString *cachedLatest = [d stringForKey:kLastLatestVerKey];
    NSString *cur = _installedKittenML ?: @"0.9.8";
    BOOL bundledRt = isBundledStandaloneRuntime();
    _updateState[@"currentVersion"] = cur;
    _updateState[@"bundledRuntime"] = @(bundledRt);
    _updateState[@"appRepoConfigured"] = @(configuredAppGitHubRepo().length > 0);
    if (last > 0) {
        _updateState[@"lastChecked"] = [self formattedTimestamp:last];
        if (!bundledRt && cachedLatest.length > 0) {
            BOOL avail = (compareSemver(cur, cachedLatest) == NSOrderedAscending);
            _updateState[@"latestVersion"] = cachedLatest;
            _updateState[@"updateAvailable"] = @(avail);
            if (avail && [_updateState[@"message"] length] == 0) {
                _updateState[@"message"] = [NSString stringWithFormat:
                    L(@"kittenml %@ ist verfügbar. Klicke zum sauberen Installieren.",
                      @"kittenml %@ is available. Click to install cleanly."), cachedLatest];
            }
        } else {
            _updateState[@"latestVersion"] = @"";
            _updateState[@"updateAvailable"] = @NO;
        }
    } else {
        _updateState[@"latestVersion"] = @"";
        _updateState[@"updateAvailable"] = @NO;
        _updateState[@"lastChecked"] = @"";
    }
}

- (NSString *)formattedTimestamp:(NSTimeInterval)ts {
    if (ts <= 0) return @"";
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateStyle = NSDateFormatterShortStyle;
    df.timeStyle = NSDateFormatterShortStyle;
    df.locale = [NSLocale localeWithLocaleIdentifier:(isEnglishUI() ? @"en_US" : @"de_DE")];
    return [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
}

- (void)checkForUpdatesManual:(BOOL)manual {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval last = [d doubleForKey:kLastUpdateTsKey];

    if (!manual) {
        [self hydrateCachedUpdateState];
        if (![self autoUpdateEnabled]) { [self pushState]; return; }
        if (last > 0 && (now - last) < 86400.0) {
            [self pushState];
            return;
        }
    }

    if ([_updateState[@"checking"] boolValue] || [_updateState[@"installing"] boolValue]) return;
    BOOL bundledRt = isBundledStandaloneRuntime();
    NSString *ghRepo = configuredAppGitHubRepo();
    BOOL checkGH = (ghRepo.length > 0);
    BOOL checkPyPI = (!bundledRt);

    _updateState[@"bundledRuntime"] = @(bundledRt);
    _updateState[@"appRepoConfigured"] = @(checkGH);
    if (!checkGH && !checkPyPI) {
        _updateState[@"checking"] = @NO;
        _updateState[@"error"] = @"";
        _updateState[@"message"] = L(@"Kein Update-Repository konfiguriert.", @"No update repository configured.");
        [self pushState];
        return;
    }

    _updateState[@"checking"] = @YES;
    _updateState[@"error"] = @"";
    _updateState[@"installError"] = @"";
    _updateState[@"message"] = @"";
    [self pushState];

    __block NSInteger remaining = (checkGH ? 1 : 0) + (checkPyPI ? 1 : 0);
    __block BOOL anySuccess = NO;
    __block NSString *ghErrMsg = nil;
    __block NSString *pypiErrMsg = nil;
    __weak typeof(self) weakSelf = self;

    void (^finishOne)(void) = ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        remaining -= 1;
        if (remaining > 0) {
            [s pushState];
            return;
        }
        s->_updateState[@"checking"] = @NO;
        if (anySuccess) {
            NSTimeInterval ts = [[NSDate date] timeIntervalSince1970];
            [d setDouble:ts forKey:kLastUpdateTsKey];
            s->_updateState[@"lastChecked"] = [s formattedTimestamp:ts];
        }
        BOOL appAvail = [s->_updateState[@"appUpdateAvailable"] boolValue];
        BOOL engAvail = (!bundledRt) && [s->_updateState[@"updateAvailable"] boolValue];
        NSString *notes = [s->_updateState[@"appReleaseNotes"] isKindOfClass:[NSString class]] ? s->_updateState[@"appReleaseNotes"] : @"";
        NSString *appLatest = [s->_updateState[@"appLatestVersion"] isKindOfClass:[NSString class]] ? s->_updateState[@"appLatestVersion"] : @"";
        NSString *engLatest = [s->_updateState[@"latestVersion"] isKindOfClass:[NSString class]] ? s->_updateState[@"latestVersion"] : @"";

        if (appAvail) {
            s->_updateState[@"error"] = @"";
            s->_updateState[@"message"] = (notes.length > 0)
                ? notes
                : [NSString stringWithFormat:L(@"KittenReader v%@ ist verfügbar.", @"KittenReader v%@ is available."), appLatest];
        } else if (engAvail) {
            s->_updateState[@"error"] = @"";
            s->_updateState[@"message"] = [NSString stringWithFormat:
                L(@"kittenml %@ ist verfügbar. Klicke zum sauberen Installieren.",
                  @"kittenml %@ is available. Click to install cleanly."), engLatest];
        } else if (!anySuccess) {
            s->_updateState[@"error"] = ghErrMsg ?: (pypiErrMsg ?: L(@"Offline oder Update-Server nicht erreichbar.", @"Offline or update server unreachable."));
            s->_updateState[@"message"] = @"";
        } else {
            s->_updateState[@"error"] = @"";
            s->_updateState[@"message"] = bundledRt
                ? [NSString stringWithFormat:L(@"KittenReader v%@ ist aktuell.", @"KittenReader v%@ is up to date."), kAppVersion]
                : L(@"Alle Komponenten sind aktuell.", @"All components are up to date.");
        }
        [s pushState];
    };

    if (checkGH) {
        NSURL *ghURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=10", ghRepo]];
        NSMutableURLRequest *ghReq = [NSMutableURLRequest requestWithURL:ghURL
                                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                         timeoutInterval:6.0];
        [ghReq setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
        [ghReq setValue:@"KittenReader-Updater" forHTTPHeaderField:@"User-Agent"];
        [[_urlSession dataTaskWithRequest:ghReq completionHandler:^(NSData *gdata, NSURLResponse *gresp, NSError *gerr) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                NSInteger statusCode = [gresp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)gresp).statusCode : 0;
                if (gerr || !gdata) {
                    ghErrMsg = L(@"Offline oder GitHub nicht erreichbar.", @"Offline or GitHub unreachable.");
                    finishOne();
                    return;
                }
                if (statusCode == 404) {
                    // Repository exists, no published release tag yet -> current version is up to date.
                    anySuccess = YES;
                    s->_updateState[@"appUpdateAvailable"] = @NO;
                    s->_updateState[@"appLatestVersion"] = kAppVersion;
                    finishOne();
                    return;
                }
                if (statusCode != 200) {
                    ghErrMsg = [NSString stringWithFormat:L(@"GitHub-Prüfung fehlgeschlagen (HTTP %ld).", @"GitHub check failed (HTTP %ld)."), (long)statusCode];
                    finishOne();
                    return;
                }
                id payload = [NSJSONSerialization JSONObjectWithData:gdata options:0 error:nil];
                if (![payload isKindOfClass:[NSArray class]] && ![payload isKindOfClass:[NSDictionary class]]) {
                    ghErrMsg = L(@"Ungültige Antwort von GitHub.", @"Invalid response from GitHub.");
                    finishOne();
                    return;
                }
                NSString *tag = nil;
                NSDictionary *rel = pickLatestGitHubRelease(payload, kAppVersion, &tag);
                if (!rel || tag.length == 0) {
                    anySuccess = YES;
                    s->_updateState[@"appUpdateAvailable"] = @NO;
                    s->_updateState[@"appLatestVersion"] = kAppVersion;
                    finishOne();
                    return;
                }
                BOOL appAvail = (compareReleaseVersions(kAppVersion, tag) == NSOrderedAscending);
                NSString *dmgURL = @"";
                NSString *dmgName = @"";
                NSString *zipURL = @"";
                NSString *zipName = @"";
                NSString *shaURL = @"";
                NSArray *assets = [rel[@"assets"] isKindOfClass:[NSArray class]] ? rel[@"assets"] : @[];
                for (NSDictionary *a in assets) {
                    NSString *an = [a[@"name"] isKindOfClass:[NSString class]] ? a[@"name"] : @"";
                    NSString *dl = [a[@"browser_download_url"] isKindOfClass:[NSString class]] ? a[@"browser_download_url"] : @"";
                    NSString *low = an.lowercaseString;
                    if (dmgURL.length == 0 && [low hasSuffix:@".dmg"]) {
                        dmgURL = dl;
                        dmgName = an;
                    } else if (zipURL.length == 0 && [low hasSuffix:@".zip"]) {
                        zipURL = dl;
                        zipName = an;
                    } else if (shaURL.length == 0 && ([low containsString:@"sha256"] || [low hasSuffix:@".sha256"])) {
                        shaURL = dl;
                    }
                }
                NSString *assetURL = dmgURL.length > 0 ? dmgURL : zipURL;
                NSString *assetName = dmgURL.length > 0 ? dmgName : zipName;
                NSString *body = [rel[@"body"] isKindOfClass:[NSString class]] ? rel[@"body"] : @"";
                NSString *notes = [[body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]].firstObject
                                   stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
                while ([notes hasPrefix:@"#"]) {
                    notes = [[notes substringFromIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                }
                if (notes.length > 140) notes = [[notes substringToIndex:139] stringByAppendingString:@"…"];
                anySuccess = YES;
                s->_updateState[@"appLatestVersion"] = tag;
                s->_updateState[@"appUpdateAvailable"] = @(appAvail);
                s->_updateState[@"appReleaseNotes"] = notes;
                s->_updateState[@"appAssetURL"] = assetURL;
                s->_updateState[@"appAssetName"] = assetName;
                s->_updateState[@"appSha256URL"] = shaURL;
                s->_updateState[@"appHtmlURL"] = [rel[@"html_url"] isKindOfClass:[NSString class]] ? rel[@"html_url"] : @"";
                finishOne();
            });
        }] resume];
    }

    if (checkPyPI) {
        NSURL *url = [NSURL URLWithString:@"https://pypi.org/pypi/kittenml/json"];
        NSURLRequest *req = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:6.0];
        [[_urlSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                if (err || !data) {
                    pypiErrMsg = L(@"Offline oder PyPI nicht erreichbar.", @"Offline or PyPI unreachable.");
                    finishOne();
                    return;
                }
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSString *latest = pickLatestCompatiblePyPIVersion(json);
                if (latest.length == 0) {
                    pypiErrMsg = L(@"Ungültige Antwort von PyPI.", @"Invalid response from PyPI.");
                    finishOne();
                    return;
                }
                [d setObject:latest forKey:kLastLatestVerKey];
                NSString *cur = s->_installedKittenML ?: @"0.9.8";
                BOOL avail = (compareSemver(cur, latest) == NSOrderedAscending);
                anySuccess = YES;
                s->_updateState[@"currentVersion"] = cur;
                s->_updateState[@"latestVersion"] = latest;
                s->_updateState[@"updateAvailable"] = @(avail);
                finishOne();
            });
        }] resume];
    }
}

- (void)downloadAppUpdateWithVerification {
    if ([_updateState[@"installing"] boolValue]) return;
    NSString *assetURLStr = _updateState[@"appAssetURL"];
    NSString *htmlURLStr = _updateState[@"appHtmlURL"];
    if (assetURLStr.length == 0) {
        if (htmlURLStr.length > 0) [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:htmlURLStr]];
        return;
    }
    NSString *rawName = ([_updateState[@"appAssetName"] length] > 0) ? _updateState[@"appAssetName"] : @"KittenReader-update.dmg";
    NSString *safeName = [rawName lastPathComponent];
    if (safeName.length == 0 || [safeName isEqualToString:@"."] || [safeName isEqualToString:@".."]) {
        safeName = @"KittenReader-update.dmg";
    }
    NSString *assetName = safeName;
    NSString *shaURLStr = _updateState[@"appSha256URL"] ?: @"";
    _updateState[@"installing"] = @YES;
    _updateState[@"installError"] = @"";
    _updateState[@"message"] = L(@"Lädt App-Update herunter…", @"Downloading app update…");
    [self pushState];

    __weak typeof(self) weakSelf = self;
    NSURL *dlURL = [NSURL URLWithString:assetURLStr];
    [[_urlSession downloadTaskWithURL:dlURL completionHandler:^(NSURL *tmpLoc, NSURLResponse *resp, NSError *err) {
        NSFileManager *fm = [NSFileManager defaultManager];
        if (err || !tmpLoc) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_updateState[@"installing"] = @NO;
                s->_updateState[@"installError"] = L(@"App-Update-Download fehlgeschlagen.", @"App update download failed.");
                [s pushState];
            });
            return;
        }

        // Verify SHA-256 on the temp file BEFORE touching ~/Downloads (fail-closed when shaURL is present).
        NSString *actualSha = [fileSHA256Hex(tmpLoc.path) lowercaseString] ?: @"";
        BOOL shaVerified = NO;
        BOOL shaFailed = NO;
        if (shaURLStr.length > 0) {
            NSURL *shaURL = [NSURL URLWithString:shaURLStr];
            NSData *sData = shaURL ? [NSData dataWithContentsOfURL:shaURL] : nil;
            NSString *sTxt = sData ? [[NSString alloc] initWithData:sData encoding:NSUTF8StringEncoding] : nil;
            if (actualSha.length == 64 && sTxt.length >= 64) {
                NSString *targetLow = assetName.lowercaseString;
                NSArray<NSString *> *lines = [sTxt componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
                NSString *expectedHash = nil;
                NSUInteger nonEmptyLines = 0;
                NSString *soleHash = nil;
                for (NSString *rawLine in lines) {
                    NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (line.length == 0) continue;
                    nonEmptyLines++;
                    NSArray<NSString *> *toks = [line componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    NSMutableArray<NSString *> *parts = [NSMutableArray array];
                    for (NSString *tk in toks) if (tk.length > 0) [parts addObject:tk];
                    if (parts.count == 0) continue;
                    NSString *h = parts[0].lowercaseString;
                    if (h.length != 64) continue;
                    if (parts.count == 1) {
                        soleHash = h;
                    } else {
                        NSString *fname = parts.lastObject;
                        if ([fname hasPrefix:@"*"]) fname = [fname substringFromIndex:1];
                        if ([[fname lastPathComponent].lowercaseString isEqualToString:targetLow]) {
                            expectedHash = h;
                            break;
                        }
                    }
                }
                if (!expectedHash && nonEmptyLines == 1 && soleHash) expectedHash = soleHash;
                if (expectedHash && [expectedHash isEqualToString:actualSha]) shaVerified = YES;
                else shaFailed = YES;
            } else {
                shaFailed = YES;
            }
        }
        if (shaFailed) {
            [fm removeItemAtURL:tmpLoc error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_updateState[@"installing"] = @NO;
                s->_updateState[@"installError"] = L(@"SHA-256-Prüfung fehlgeschlagen · Datei verworfen.", @"SHA-256 verification failed · file discarded.");
                [s pushState];
            });
            return;
        }

        NSString *downloads = [NSHomeDirectory() stringByAppendingPathComponent:@"Downloads"];
        NSString *dest = [downloads stringByAppendingPathComponent:assetName];
        [fm removeItemAtPath:dest error:nil];
        NSError *mvErr = nil;
        [fm moveItemAtURL:tmpLoc toURL:[NSURL fileURLWithPath:dest] error:&mvErr];
        if (mvErr) {
            [fm removeItemAtURL:tmpLoc error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                s->_updateState[@"installing"] = @NO;
                s->_updateState[@"installError"] = mvErr.localizedDescription ?: @"Move error";
                [s pushState];
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_updateState[@"installing"] = @NO;
            s->_updateState[@"message"] = shaVerified
                ? [NSString stringWithFormat:L(@"%@ geladen & per SHA-256 geprüft (in Downloads).", @"%@ downloaded & SHA-256 verified (in Downloads)."), assetName]
                : [NSString stringWithFormat:L(@"%@ in Downloads gespeichert.", @"%@ saved to Downloads."), assetName];
            [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:dest]]];
            [s pushState];
        });
    }] resume];
}

- (void)installUpdateCleanly {
    if ([_updateState[@"checking"] boolValue] || [_updateState[@"installing"] boolValue]) return;
    if (isBundledStandaloneRuntime()) {
        _updateState[@"installError"] = @"";
        _updateState[@"message"] = L(@"Im signierten App-Bundle erfolgen Updates direkt über GitHub-App-Releases.",
                                     @"In the signed app bundle, updates are delivered via GitHub app releases.");
        [self pushState];
        return;
    }

    // Cancel any active speech cleanly before stopping daemon so speakText completion cannot clobber state.
    if (_isRecording) [self stopMicRecording];
    [self stopPendingSamplePlayback];
    [self cancelOverlayAutoHide];
    [_speedRestartTimer invalidate];
    _speedRestartTimer = nil;
    _speedRestartAnchorWord = -1;
    [_audioStreamer stopImmediate];
    if (_previewTask && _previewTask.isRunning) { [_previewTask terminate]; _previewTask = nil; }
    if (_downloadTask && _downloadTask.isRunning) { [_downloadTask terminate]; _downloadTask = nil; }
    if (_importTask && _importTask.isRunning) { [_importTask terminate]; _importTask = nil; }
    _speakGeneration++;
    _speaking = NO;
    _paused = NO;
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    _overlayShownInSession = NO;
    [_overlay hide];

    _updateState[@"installing"] = @YES;
    _updateState[@"error"] = @"";
    _updateState[@"installError"] = @"";
    _updateState[@"message"] = L(@"Stoppe laufenden Daemon und gebe Speicher frei…", @"Stopping running daemon and releasing memory…");
    _busy = YES;
    _statusError = NO;
    _statusText = _updateState[@"message"];
    [self pushState];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        // 1. Cleanly stop daemon & playback and wait for process exit
        NSTask *stopTask = [[NSTask alloc] init];
        stopTask.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        stopTask.arguments = @[@"--stop-daemon"];
        stopTask.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        stopTask.standardError = [NSFileHandle fileHandleWithNullDevice];
        if ([stopTask launchAndReturnError:nil]) [stopTask waitUntilExit];

        // Remove stale app temp wav files only
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *tmpDir = NSTemporaryDirectory();
        for (NSString *f in [fm contentsOfDirectoryAtPath:tmpDir error:nil]) {
            if ([f hasPrefix:@"kitten_"] && [f hasSuffix:@".wav"]) {
                [fm removeItemAtPath:[tmpDir stringByAppendingPathComponent:f] error:nil];
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_updateState[@"message"] = L(@"Installiere neuestes kittenml (ohne Cache-Altlasten)…", @"Installing latest kittenml (no stale cache)…");
            s->_statusText = s->_updateState[@"message"];
            [s pushState];
        });

        // 2. Upgrade kittenml without pulling PyTorch into the lean ONNX base runtime!
        NSTask *pipTask = [[NSTask alloc] init];
        pipTask.executableURL = [NSURL fileURLWithPath:venvPythonPath()];
        pipTask.arguments = @[@"-B", @"-m", @"pip", @"install", @"--upgrade", @"--no-deps", @"--no-cache-dir", @"kittenml"];
        pipTask.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        NSPipe *errPipe = [NSPipe pipe];
        pipTask.standardError = errPipe;

        __block NSData *errData = nil;
        BOOL launched = [pipTask launchAndReturnError:nil];
        if (launched) {
            errData = [errPipe.fileHandleForReading readDataToEndOfFile];
            [pipTask waitUntilExit];
        }
        int rc = launched ? pipTask.terminationStatus : -1;
        NSString *rawErr = errData ? ([[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] ?: @"") : @"";
        NSString *shortErr = conciseFirstErrorLine(rawErr);

        // 3. Restart warm daemon cleanly
        NSTask *warmTask = [[NSTask alloc] init];
        warmTask.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        warmTask.arguments = @[@"--warmup"];
        warmTask.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        warmTask.standardError = [NSFileHandle fileHandleWithNullDevice];
        if ([warmTask launchAndReturnError:nil]) [warmTask waitUntilExit];

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s probeInstalledVersions:^{
                s->_updateState[@"installing"] = @NO;
                s->_busy = NO;
                if (rc == 0) {
                    s->_updateState[@"updateAvailable"] = @NO;
                    s->_updateState[@"latestVersion"] = s->_installedKittenML ?: @"0.9.8";
                    s->_updateState[@"installError"] = @"";
                    s->_updateState[@"message"] = [NSString stringWithFormat:L(@"Sauber aktualisiert auf kittenml %@ · Altlasten entfernt.", @"Cleanly updated to kittenml %@ · Old cache removed."), s->_installedKittenML];
                    [s syncReadyStatusIfIdle];
                } else {
                    s->_updateState[@"installError"] = shortErr.length > 0 ? shortErr : L(@"Update fehlgeschlagen.", @"Update failed.");
                    s->_updateState[@"message"] = @"";
                    s->_statusText = L(@"Update fehlgeschlagen · Details im Info-Tab", @"Update failed · See About tab");
                    s->_statusError = YES;
                }
                [s pushState];
            }];
        });
    });
}

#pragma mark - Process & kqueue State Watcher

- (void)startLiveStateWatcher {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@".kitten-reader"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    _stateDirFD = open(dir.UTF8String, O_EVTONLY);
    if (_stateDirFD < 0) return;

    _stateWatcher = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)_stateDirFD,
                                           DISPATCH_VNODE_WRITE | DISPATCH_VNODE_RENAME,
                                           dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    if (!_stateWatcher) {
        close(_stateDirFD);
        _stateDirFD = -1;
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(_stateWatcher, ^{ [weakSelf readExternalStateFile]; });
    int fd = _stateDirFD;
    dispatch_source_set_cancel_handler(_stateWatcher, ^{ if (fd >= 0) close(fd); });
    dispatch_resume(_stateWatcher);
}

- (void)pushChunkToMain:(NSDictionary *)chunk {
    if (!_webReady || !_webView || !chunk) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:chunk options:0 error:nil];
    if (!d) return;
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__kittenChunk && window.__kittenChunk(%@);", s];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (void)pushReadTextToMain:(NSString *)text {
    if (!_webReady || !_webView) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:@[text ?: @""] options:0 error:nil];
    if (!d) return;
    NSString *arr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"(function(a){window.__kittenSetReadText && window.__kittenSetReadText(a[0]);})(%@);", arr];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (NSDictionary *)overlayPayloadWithChunk:(NSDictionary *)chunk {
    NSMutableDictionary *d = [@{
        @"uiLang": isEnglishUI() ? @"en" : @"de",
        @"theme": [[NSUserDefaults standardUserDefaults] stringForKey:kThemeKey] ?: @"smokyFire",
        @"mode": [self resolvedAppearanceMode],
        @"layout": [self selectedOverlayMode],
        @"hideHairlines": @([self hideHairlines]),
        @"readerFontSize": [self selectedReaderFontSize],
        @"reduceTransparency": @([NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceTransparency),
        @"voice": _overlayVoice.length > 0 ? _overlayVoice : ([self activeClonedVoice][@"name"] ?: [self selectedVoice]),
        @"model": _overlayModel.length > 0 ? _overlayModel : [self currentModelInfo][@"short"],
        @"speed": @(_overlaySpeed > 0 ? _overlaySpeed : [self selectedSpeed]),
        @"speaking": @(_speaking),
        @"paused": @(_paused),
        @"prepared": @(_prepared),
        @"text": _sessionText ?: @"",
        @"bookmarkWord": @(_bookmarkWord),
        @"rangeEnd": @(_bookmarkRangeEnd >= _bookmarkWord ? _bookmarkRangeEnd : _bookmarkWord)
    } mutableCopy];
    if (chunk) d[@"chunk"] = chunk;
    return d;
}

- (void)cancelOverlayAutoHide {
    [_overlayAutoHideTimer invalidate];
    _overlayAutoHideTimer = nil;
}

- (void)scheduleOverlayAutoHide:(NSTimeInterval)delay {
    [self cancelOverlayAutoHide];
    __weak typeof(self) weakSelf = self;
    _overlayAutoHideTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *t) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        BOOL wasPreview = s->_inPreview;
        s->_inPreview = NO;
        s->_previewShowsSample = NO;
        if (wasPreview) {
            if ([s shouldShowOverlayNow] && (s->_speaking || s->_paused || s->_stayAfterEndActive)) {
                s->_overlayShownInSession = YES;
                NSDictionary *syncChunk = s->_speaking ? [s currentSyncedChunkForOverlay] : nil;
                [s->_overlay pushStatePayload:[s overlayPayloadWithChunk:syncChunk]];
            } else {
                [s->_overlay fadeOut];
            }
            return;
        }
        if (!s->_speaking && !s->_paused && !s->_stayAfterEndActive) {
            [s->_overlay fadeOut];
        }
    }];
}

- (BOOL)sessionBelongsToTab {
    return ([_sessionSource isEqualToString:@"tab"] || [_sessionSource isEqualToString:@"clipboardTab"]);
}

- (void)readExternalStateFile {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@".kitten-reader/state.txt"];
    struct stat stBuf;
    if (stat(path.UTF8String, &stBuf) != 0) return;
    // Ignore unrelated directory writes (e.g. afplay.pid create/unlink) so finished chunks never replay in UI.
    @synchronized (self) {
        if (stBuf.st_ino == _lastStateIno &&
            stBuf.st_mtimespec.tv_sec == _lastStateMtimeSec &&
            stBuf.st_mtimespec.tv_nsec == _lastStateMtimeNsec) {
            return;
        }
        _lastStateIno = stBuf.st_ino;
        _lastStateMtimeSec = stBuf.st_mtimespec.tv_sec;
        _lastStateMtimeNsec = stBuf.st_mtimespec.tv_nsec;
    }
    NSString *raw = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!raw) return;
    NSArray<NSString *> *parts = [[raw stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsSeparatedByString:@"\t"];
    if (parts.count == 0) return;
    NSString *st = parts[0];

    dispatch_async(dispatch_get_main_queue(), ^{
        NSUInteger sessId = (parts.count > 7) ? (NSUInteger)[parts[7] longLongValue] : 0;

        if ([st isEqualToString:@"speaking"] || [st isEqualToString:@"preparing"]) {
            NSString *mid = parts.count > 1 ? parts[1] : [self selectedModelId];
            NSString *voice = parts.count > 2 ? parts[2] : [self selectedVoice];
            double spd = parts.count > 3 ? [parts[3] doubleValue] : [self selectedSpeed];
            NSInteger wStart = parts.count > 4 ? [parts[4] integerValue] : 0;
            NSInteger wEnd = parts.count > 5 ? [parts[5] integerValue] : 0;
            NSInteger durMs = parts.count > 6 ? [parts[6] integerValue] : 0;
            NSString *chunkText = parts.count > 8 ? parts[8] : (parts.count > 7 ? parts[7] : (parts.count > 4 ? parts[4] : @""));
            NSMutableArray<NSNumber *> *wordEndsMs = nil;
            if (parts.count > 9 && [parts[9] length] > 0) {
                NSArray<NSString *> *toks = [parts[9] componentsSeparatedByString:@","];
                wordEndsMs = [NSMutableArray arrayWithCapacity:toks.count];
                for (NSString *tok in toks) {
                    NSInteger v = [tok integerValue];
                    if (v > 0) [wordEndsMs addObject:@(v)];
                }
            }
            BOOL recalibrate = (parts.count > 10 && [parts[10] integerValue] != 0);

            // Deterministically ignore events from any older/preempted session.
            if (sessId > 0 && sessId != self->_speakGeneration) {
                return;
            }

            NSString *shortM = mid.lastPathComponent;
            for (NSDictionary *m in [self allModels]) {
                if ([m[@"id"] isEqualToString:mid]) { shortM = m[@"short"]; break; }
            }
            [self cancelOverlayAutoHide];
            self->_inPreview = NO;
            self->_previewShowsSample = NO;
            self->_overlayDismissedByUser = NO;
            self->_stayAfterEndActive = NO;
            self->_speaking = YES;
            self->_paused = NO;
            self->_overlayVoice = voice;
            self->_overlayModel = shortM;
            self->_overlaySpeed = (spd > 0 ? spd : 1.1);

            BOOL externalCLI = (sessId == 0);
            if (externalCLI && chunkText.length > 0) {
                self->_sessionText = chunkText;
                self->_sessionSource = @"external";
                wStart = 0;
                wEnd = 0;
            }
            BOOL preserveClock = (recalibrate
                && [st isEqualToString:@"speaking"]
                && self->_lastLiveChunk != nil
                && [self->_lastLiveChunk[@"status"] isEqualToString:@"speaking"]
                && [self->_lastLiveChunk[@"wordStart"] integerValue] == wStart
                && [self->_lastLiveChunk[@"wordEnd"] integerValue] == wEnd);
            if (!preserveClock) {
                self->_bookmarkWord = wStart;
                self->_bookmarkRangeEnd = wStart;
            }
            self->_chunkSeq++;
            NSMutableDictionary *chunk = [@{
                @"status": st,
                @"wordStart": @(wStart),
                @"wordEnd": @(wEnd),
                @"durationMs": @(durMs),
                @"chunkText": chunkText ?: @"",
                @"recalibrate": @(recalibrate),
                @"seq": @(self->_chunkSeq)
            } mutableCopy];
            if (wordEndsMs.count > 0) {
                chunk[@"wordEndsMs"] = wordEndsMs;
            }
            self->_lastLiveChunk = chunk;
            if (!preserveClock) {
                self->_lastLiveChunkTime = CACurrentMediaTime();
            }

            if ([self sessionBelongsToTab]) [self pushChunkToMain:chunk];
            if (self->_overlay.isVisible) {
                self->_overlayShownInSession = YES;
                if (externalCLI && !recalibrate) {
                    [self->_overlay pushStatePayload:[self overlayPayloadWithChunk:chunk]];
                } else {
                    [self->_overlay pushChunk:chunk];
                }
            } else if ([self shouldShowOverlayNow]) {
                self->_overlayShownInSession = YES;
                [self->_overlay showWithPayload:[self overlayPayloadWithChunk:chunk] animated:YES];
            }
        } else if ([st isEqualToString:@"stopped"]) {
            // Ignore stale --stop events belonging to an already superseded generation!
            if (sessId > 0 && sessId != self->_speakGeneration) {
                return;
            }
            if (sessId == 0 && self->_speaking) {
                self->_speaking = NO;
                self->_paused = YES;
                self->_chunkSeq++;
                NSDictionary *chunk = @{@"status": @"stopped", @"wordStart": @(-1), @"seq": @(self->_chunkSeq)};
                if ([self sessionBelongsToTab]) [self pushChunkToMain:chunk];
                if (self->_overlay.isVisible) [self->_overlay pushChunk:chunk];
                [self pushState];
            }
        } else if ([st isEqualToString:@"idle"]) {
            if ([self->_sessionSource isEqualToString:@"external"]) {
                self->_speaking = NO;
                self->_paused = NO;
                self->_lastLiveChunk = nil;
                self->_chunkSeq++;
                NSDictionary *chunk = @{@"status": @"idle", @"seq": @(self->_chunkSeq)};
                [self->_overlay pushChunk:chunk];
                BOOL shouldStay = ([self shouldShowOverlayNow] && [[self selectedOverlayAfterEnd] isEqualToString:@"stay"] && self->_overlayShownInSession && !self->_overlayDismissedByUser);
                self->_stayAfterEndActive = shouldStay;
                if (!shouldStay && self->_overlay.isVisible) {
                    [self scheduleOverlayAutoHide:([self shouldShowOverlayNow] ? 1.2 : 0.6)];
                }
                [self pushState];
            }
        }
    });
}

- (void)launchPlaybackArgs:(NSArray<NSString *> *)args stdinText:(NSString *)stdinText completion:(void (^)(int, NSString *))completion {
    dispatch_async(_controlQueue, ^{
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        task.arguments = args;
        NSPipe *inPipe = stdinText ? [NSPipe pipe] : nil;
        if (inPipe) task.standardInput = inPipe;
        task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        NSPipe *errPipe = [NSPipe pipe];
        task.standardError = errPipe;

        task.terminationHandler = ^(NSTask *finished) {
            NSData *errData = nil;
            @try {
                errData = [errPipe.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
            } @catch (NSException *ex) { (void)ex; }
            NSString *errStr = [[[NSString alloc] initWithData:(errData ?: [NSData data]) encoding:NSUTF8StringEncoding] ?: @""
                                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            int code = finished.terminationStatus;
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(code, errStr); });
        };

        NSError *err = nil;
        if (![task launchAndReturnError:&err]) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(-1, err.localizedDescription ?: @"Launch error"); });
            return;
        }
        if (inPipe) {
            NSData *d = [stdinText dataUsingEncoding:NSUTF8StringEncoding];
            @try {
                if (d.length > 0) [inPipe.fileHandleForWriting writeData:d error:nil];
                [inPipe.fileHandleForWriting closeAndReturnError:nil];
            } @catch (NSException *ex) { (void)ex; }
        }
        // Returns immediately without blocking _controlQueue while audio plays; strictly FIFO with stop!
    });
}

- (void)runControlStopForSession:(NSUInteger)stopGen completion:(void (^)(void))completion {
    dispatch_async(_controlQueue, ^{
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        task.arguments = @[@"--stop", @"--session", [NSString stringWithFormat:@"%lu", (unsigned long)stopGen]];
        task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        task.standardError = [NSFileHandle fileHandleWithNullDevice];
        if ([task launchAndReturnError:nil]) [task waitUntilExit];
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
    });
}

- (void)runKittenArgs:(NSArray<NSString *> *)args stdinText:(NSString *)stdinText completion:(void (^)(int, NSString *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        task.arguments = args;
        NSPipe *inPipe = stdinText ? [NSPipe pipe] : nil;
        if (inPipe) task.standardInput = inPipe;
        NSPipe *errPipe = [NSPipe pipe];
        task.standardError = errPipe;

        NSError *err = nil;
        if (![task launchAndReturnError:&err]) {
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(-1, err.localizedDescription ?: @"Launch error"); });
            return;
        }
        if (inPipe) {
            NSData *d = [stdinText dataUsingEncoding:NSUTF8StringEncoding];
            @try {
                if (d.length > 0) [inPipe.fileHandleForWriting writeData:d error:nil];
                [inPipe.fileHandleForWriting closeAndReturnError:nil];
            } @catch (NSException *ex) { (void)ex; }
        }
        [task waitUntilExit];
        NSData *errData = nil;
        @try {
            errData = [errPipe.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
        } @catch (NSException *ex) { (void)ex; }
        NSString *errStr = [[[NSString alloc] initWithData:(errData ?: [NSData data]) encoding:NSUTF8StringEncoding] ?: @""
                            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        int code = task.terminationStatus;
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(code, errStr); });
    });
}

- (void)speakText:(NSString *)text overrideClone:(NSDictionary *)overrideClone {
    [self speakText:text startWord:0 source:@"service" overrideClone:overrideClone fromOverlay:NO];
}

- (void)speakText:(NSString *)text startWord:(NSInteger)startWord source:(NSString *)source overrideClone:(NSDictionary *)overrideClone {
    [self speakText:text startWord:startWord source:source overrideClone:overrideClone fromOverlay:NO];
}

- (void)speakText:(NSString *)text startWord:(NSInteger)startWord source:(NSString *)source overrideClone:(NSDictionary *)overrideClone fromOverlay:(BOOL)fromOverlay {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        _statusText = L(@"Bitte zuerst Text eingeben oder kopieren.", @"Enter or copy text first.");
        _statusError = NO;
        [self pushState];
        return;
    }

    if (_isRecording) [self stopMicRecording];
    [self stopPendingSamplePlayback];
    [self cancelOverlayAutoHide];
    [_speedRestartTimer invalidate];
    _speedRestartTimer = nil;
    _speedRestartAnchorWord = -1;
    [_audioStreamer stopImmediate];
    if (_previewTask && _previewTask.isRunning) { [_previewTask terminate]; _previewTask = nil; }
    if (_downloadTask && _downloadTask.isRunning) { [_downloadTask terminate]; _downloadTask = nil; }
    if (_importTask && _importTask.isRunning) { [_importTask terminate]; _importTask = nil; }
    _speakGeneration++;
    NSUInteger gen = _speakGeneration;

    NSDictionary *clone = overrideClone ?: [self activeClonedVoice];
    NSString *selMid = [self selectedModelId];
    if ([selMid isEqualToString:kCustomCloneModelId] && !clone) {
        NSArray *clones = [self clonedVoices];
        if (clones.count > 0) {
            clone = clones[0];
            [[NSUserDefaults standardUserDefaults] setObject:clone[@"id"] forKey:kActiveCloneIdKey];
        } else {
            _statusText = L(@"Bitte unter „Modelle“ zuerst ein Audio-Sample für Custom (Voice Cloning) speichern.",
                            @"Save a voice sample under Models first to use Custom (Voice Cloning).");
            _statusError = YES;
            [self pushState];
            return;
        }
    }

    if (clone) {
        NSString *ap = clone[@"audioPath"] ?: @"";
        if (ap.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:ap]) {
            NSString *msg = [NSString stringWithFormat:L(@"Referenz-Audio für „%@“ nicht gefunden.", @"Reference audio for \"%@\" not found."), clone[@"name"] ?: @""];
            _statusText = msg;
            _statusError = YES;
            [self pushFeedback:@"clone-feedback" text:msg isError:YES];
            [self pushState];
            return;
        }
    }

    NSString *effectiveModel = clone ? @"KittenML/kitten-tts-2" : backingRepoIdForModel(selMid);
    if ([effectiveModel hasPrefix:@"/"] && !resolvedLocalModelDir(effectiveModel)) {
        _statusText = L(@"Lokaler Modellordner nicht gefunden (verschoben oder gelöscht).",
                        @"Local model folder not found (moved or deleted).");
        _statusError = YES;
        [self pushState];
        return;
    }
    NSString *shortModel = clone ? @"Custom · Ternary" : [self currentModelInfo][@"short"];
    NSString *voiceDisplay = clone ? clone[@"name"] : [self selectedVoice];
    double spd = [self selectedSpeed];
    NSInteger clampedWord = MAX(0, startWord);

    NSString *selQual = [self selectedQualityForModel:effectiveModel lang:[self selectedSpeechLang]];
    NSMutableArray *args = [@[@"--model", effectiveModel, @"--voice", [self selectedVoice],
                              @"--lang", [self selectedSpeechLang], @"--speed", [NSString stringWithFormat:@"%.2f", spd],
                              @"--quality", selQual,
                              @"--sentence-pause", [NSString stringWithFormat:@"%ld", (long)[self sentencePauseMilliseconds]],
                              @"--session", [NSString stringWithFormat:@"%lu", (unsigned long)gen]] mutableCopy];
    if ([self modelNormalizeEnabled]) {
        [args addObject:@"--normalize-model"];
    }
    if (clampedWord > 0) {
        [args addObjectsFromArray:@[@"--start-word", [NSString stringWithFormat:@"%ld", (long)clampedWord]]];
    }
    if (clone) {
        [args addObjectsFromArray:@[@"--ref-audio", clone[@"audioPath"]]];
        if ([clone[@"referenceText"] length] > 0) [args addObjectsFromArray:@[@"--ref-text", clone[@"referenceText"]]];
    }
    [args addObject:@"--stdin"];

    _sessionText = trimmed;
    _sessionSource = source ?: @"tab";
    _sessionClone = clone;
    _overlayVoice = voiceDisplay;
    _overlayModel = shortModel;
    _overlaySpeed = spd;
    _bookmarkWord = clampedWord;
    _bookmarkRangeEnd = clampedWord;
    _inPreview = NO;
    _previewShowsSample = NO;
    _overlayDismissedByUser = NO;
    _stayAfterEndActive = NO;
    _overlayShownInSession = NO;
    _paused = NO;
    _prepared = NO;
    _busy = YES;
    _speaking = YES;
    _statusError = NO;
    _statusText = [NSString stringWithFormat:L(@"Spricht (%@, %@)…", @"Speaking (%@, %@)…"), voiceDisplay, shortModel];

    if ([_sessionSource isEqualToString:@"clipboardTab"]) {
        [self pushReadTextToMain:trimmed];
    }

    _chunkSeq++;
    NSDictionary *prepChunk = @{
        @"status": @"preparing",
        @"wordStart": @(clampedWord),
        @"wordEnd": @(clampedWord + 1),
        @"durationMs": @0,
        @"seq": @(_chunkSeq)
    };
    self->_lastLiveChunk = prepChunk;
    self->_lastLiveChunkTime = CACurrentMediaTime();
    [self pushState];
    if ([self sessionBelongsToTab]) [self pushChunkToMain:prepChunk];
    if (fromOverlay) {
        _overlayShownInSession = YES;
        if (_overlay.isVisible) {
            // User clicked Play/Word/Reset inside the visible overlay: update in place with zero hide/re-show!
            [_overlay pushStatePayload:[self overlayPayloadWithChunk:prepChunk]];
        } else {
            // User clicked during an active fadeOut: cancel fadeOut and bring smoothly back to alpha 1.0!
            [_overlay showWithPayload:[self overlayPayloadWithChunk:prepChunk] animated:YES];
        }
    } else if ([self shouldShowOverlayNow]) {
        _overlayShownInSession = YES;
        if (_overlay.isVisible) {
            [_overlay pushStatePayload:[self overlayPayloadWithChunk:prepChunk]];
        } else {
            [_overlay showWithPayload:[self overlayPayloadWithChunk:prepChunk] animated:YES];
        }
    } else if (_overlay.isVisible) {
        [_overlay fadeOut];
    }

    [self launchPlaybackArgs:args stdinText:trimmed completion:^(int code, NSString *errText) {
        if (gen != self->_speakGeneration) return;
        if (self->_paused) return;
        self->_busy = NO;
        self->_speaking = NO;
        self->_lastLiveChunk = nil;
        self->_bookmarkWord = -1;
        self->_bookmarkRangeEnd = -1;
        self->_chunkSeq++;
        NSDictionary *idleChunk = @{@"status": @"idle", @"seq": @(self->_chunkSeq)};
        if ([self sessionBelongsToTab]) [self pushChunkToMain:idleChunk];
        [self->_overlay pushChunk:idleChunk];
        BOOL shouldStay = ([self shouldShowOverlayNow] && [[self selectedOverlayAfterEnd] isEqualToString:@"stay"] && self->_overlayShownInSession && !self->_overlayDismissedByUser);
        self->_stayAfterEndActive = shouldStay;
        if (!shouldStay && self->_overlay.isVisible) {
            [self scheduleOverlayAutoHide:([self shouldShowOverlayNow] ? 1.2 : 0.6)];
        }
        if (code == 0) {
            [self syncReadyStatusIfIdle];
        } else {
            self->_statusError = YES;
            self->_statusText = [NSString stringWithFormat:L(@"Fehler: %@", @"Error: %@"), errText.length > 0 ? errText : @"Playback failed"];
        }
        [self pushState];
    }];
}

- (void)stopSpeakingAtWord:(NSInteger)wordIndex rangeEnd:(NSInteger)rangeEnd {
    [_audioStreamer stopImmediate];
    BOOL wasActive = (_speaking || _paused || _inPreview);
    BOOL promotePreview = (_inPreview && _previewShowsSample);
    [self cancelOverlayAutoHide];
    [_speedRestartTimer invalidate];
    _speedRestartTimer = nil;
    _speedRestartAnchorWord = -1;
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    if (promotePreview) {
        _sessionText = [self previewSampleText];
        _sessionSource = @"preview";
        _sessionClone = nil;
    }
    _speakGeneration++;
    NSUInteger stopGen = _speakGeneration;
    _speaking = NO;
    _busy = NO;
    if (!wasActive) {
        [self runControlStopForSession:stopGen completion:nil];
        return;
    }
    _paused = (_sessionText.length > 0);
    _prepared = NO;
    if (wordIndex >= 0) {
        _bookmarkWord = wordIndex;
        _bookmarkRangeEnd = (rangeEnd >= wordIndex) ? rangeEnd : wordIndex;
        [self saveReadingPositionForCurrentDoc];
    }
    _chunkSeq++;
    NSInteger emittedWord = (wordIndex >= 0) ? _bookmarkWord : -1;
    NSInteger emittedEnd = (wordIndex >= 0) ? _bookmarkRangeEnd : -1;
    NSDictionary *stopChunk = @{
        @"status": @"stopped",
        @"wordStart": @(emittedWord),
        @"rangeEnd": @(emittedEnd),
        @"seq": @(_chunkSeq)
    };
    if ([self sessionBelongsToTab]) [self pushChunkToMain:stopChunk];
    if (_overlay.isVisible) {
        [_overlay pushStatePayload:[self overlayPayloadWithChunk:stopChunk]];
    }
    _lastLiveChunk = nil;
    _statusText = L(@"Pausiert · Position gemerkt", @"Paused · Position bookmarked");
    _statusError = NO;
    [self pushState];
    [self runControlStopForSession:stopGen completion:nil];
}

- (void)stopSpeakingAtWord:(NSInteger)wordIndex {
    [self stopSpeakingAtWord:wordIndex rangeEnd:wordIndex];
}

- (void)overlayDidRequestStopAtWord:(NSInteger)wordIndex { [self stopSpeakingAtWord:wordIndex rangeEnd:wordIndex]; }
- (void)overlayDidRequestResumeFromWord:(NSInteger)wordIndex {
    if (_inPreview && _previewShowsSample) {
        [self speakText:[self previewSampleText] startWord:MAX(0, wordIndex) source:@"preview" overrideClone:nil fromOverlay:YES];
        return;
    }
    if (_sessionText.length == 0) return;
    [self speakText:_sessionText startWord:MAX(0, wordIndex) source:(_sessionSource ?: @"service") overrideClone:_sessionClone fromOverlay:YES];
}
- (void)overlayDidRequestSeekWord:(NSInteger)wordIndex {
    if (_inPreview && _previewShowsSample) {
        [self speakText:[self previewSampleText] startWord:MAX(0, wordIndex) source:@"preview" overrideClone:nil fromOverlay:YES];
        return;
    }
    if (_sessionText.length == 0) return;
    [self speakText:_sessionText startWord:MAX(0, wordIndex) source:(_sessionSource ?: @"service") overrideClone:_sessionClone fromOverlay:YES];
}
- (void)overlayDidSetBookmark:(NSInteger)wordIndex rangeEnd:(NSInteger)rangeEnd {
    [self cancelOverlayAutoHide];
    if (_inPreview && _previewShowsSample) {
        _sessionText = [self previewSampleText];
        _sessionSource = @"preview";
        _sessionClone = nil;
    }
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    NSInteger wi = MAX(0, wordIndex);
    NSInteger re = MAX(wi, rangeEnd);
    if (_speaking) {
        [self stopSpeakingAtWord:wi rangeEnd:re];
        return;
    }
    _bookmarkWord = wi;
    _bookmarkRangeEnd = re;
    _paused = (_sessionText.length > 0);
    _chunkSeq++;
    NSDictionary *bmChunk = @{@"status": @"stopped", @"wordStart": @(wi), @"rangeEnd": @(re), @"seq": @(_chunkSeq)};
    if ([self sessionBelongsToTab]) [self pushChunkToMain:bmChunk];
    if (_overlay.isVisible) [_overlay pushStatePayload:[self overlayPayloadWithChunk:bmChunk]];
    _statusText = L(@"Pausiert · Position gemerkt", @"Paused · Position bookmarked");
    _statusError = NO;
    [self pushState];
}
- (void)overlayDidRequestReset {
    if (_inPreview && _previewShowsSample) {
        [self speakText:[self previewSampleText] startWord:0 source:@"preview" overrideClone:nil fromOverlay:YES];
        return;
    }
    if (_sessionText.length == 0) return;
    _bookmarkWord = 0;
    _bookmarkRangeEnd = 0;
    [self speakText:_sessionText startWord:0 source:(_sessionSource ?: @"service") overrideClone:_sessionClone fromOverlay:YES];
}
- (void)overlayDidChangeMode:(NSString *)mode {
    [[NSUserDefaults standardUserDefaults] setObject:mode forKey:kOverlayModeKey];
    if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
    [self pushState];
}
- (void)prepareTextForReading:(NSString *)text revealOverlay:(BOOL)revealOverlay switchToReadTab:(BOOL)switchToReadTab {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        _statusText = L(@"Zwischenablage enthält keinen Text.", @"Clipboard contains no text.");
        _statusError = NO;
        [self pushState];
        return;
    }

    [self cancelOverlayAutoHide];
    if (_speaking) {
        _speakGeneration++;
        NSUInteger stopGen = _speakGeneration;
        _speaking = NO;
        _busy = NO;
        [self runControlStopForSession:stopGen completion:nil];
    }

    NSDictionary *clone = [self activeClonedVoice];
    _sessionText = trimmed;
    _sessionSource = @"tab";
    _sessionClone = clone;
    _overlayVoice = clone ? clone[@"name"] : [self selectedVoice];
    _overlayModel = clone ? @"Custom · Ternary" : [self currentModelInfo][@"short"];
    _overlaySpeed = [self selectedSpeed];
    _bookmarkWord = 0;
    _bookmarkRangeEnd = 0;
    _inPreview = NO;
    _previewShowsSample = NO;
    _overlayDismissedByUser = NO;
    _stayAfterEndActive = NO;
    _paused = YES;
    _prepared = YES;
    _lastLiveChunk = nil;

    if (switchToReadTab && _webReady && _webView) {
        [_webView evaluateJavaScript:@"window.__kittenSwitchTab && window.__kittenSwitchTab('read');" completionHandler:nil];
    }
    [self pushReadTextToMain:trimmed];

    _chunkSeq++;
    NSDictionary *readyChunk = @{@"status": @"stopped", @"wordStart": @0, @"rangeEnd": @0, @"seq": @(_chunkSeq)};
    [self pushChunkToMain:readyChunk];

    if (revealOverlay || _overlay.isVisible || [self shouldShowOverlayNow]) {
        _overlayShownInSession = YES;
        [_overlay showWithPayload:[self overlayPayloadWithChunk:readyChunk] animated:YES];
    }

    _statusText = L(@"Text bereit · Klick oder ⌘↩ zum Vorlesen", @"Text ready · Click or ⌘↩ to speak");
    _statusError = NO;
    [self pushState];
}

- (void)prepareClipboardForReading:(id)sender {
    (void)sender;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    _lastConsumedPasteboardChangeCount = pb.changeCount;
    NSDictionary *payload = extractPayloadFromPasteboard(pb);
    BOOL revealHUD = ![self isMainWindowFrontmost] || [[self selectedOverlayVisibility] isEqualToString:@"always"] || _overlay.isVisible;
    if (!payload) {
        [self prepareTextForReading:@"" revealOverlay:revealHUD switchToReadTab:YES];
        return;
    }
    [self handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:NO];
}

- (void)clearCurrentDocumentContext {
    _docKey = nil;
    _docTitle = nil;
    _docChapters = nil;
    _docChapterIdx = 0;
}

- (void)applyImportedDocument:(NSDictionary *)doc
                       docKey:(NSString *)docKey
                revealOverlay:(BOOL)revealOverlay
              switchToReadTab:(BOOL)switchToReadTab
                  statusLabel:(NSString *)statusLabel {
    NSArray<NSDictionary *> *chapters = [doc[@"chapters"] isKindOfClass:[NSArray class]] ? doc[@"chapters"] : nil;
    if (chapters.count == 0) {
        _statusText = L(@"Kein lesbarer Text gefunden.", @"No readable text found.");
        _statusError = YES;
        [self pushState];
        return;
    }
    _docKey = docKey;
    _docTitle = [doc[@"title"] isKindOfClass:[NSString class]] ? doc[@"title"] : @"";
    _docChapters = chapters;

    NSDictionary *saved = [self savedReadingPositionForDocKey:docKey];
    NSInteger chIdx = saved ? [saved[@"chapter"] integerValue] : 0;
    if (chIdx < 0 || chIdx >= (NSInteger)chapters.count) chIdx = 0;
    NSInteger savedWord = saved ? MAX(0, [saved[@"word"] integerValue]) : 0;
    _docChapterIdx = chIdx;

    NSString *chapterText = chapters[chIdx][@"text"] ?: @"";
    [self prepareTextForReading:chapterText revealOverlay:revealOverlay switchToReadTab:switchToReadTab];

    if (savedWord > 0) {
        NSArray<NSString *> *words = [[chapterText componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                                      filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
        if (savedWord < (NSInteger)words.count) {
            _bookmarkWord = savedWord;
            _bookmarkRangeEnd = savedWord;
            _chunkSeq++;
            NSDictionary *bmChunk = @{@"status": @"stopped", @"wordStart": @(savedWord), @"rangeEnd": @(savedWord), @"seq": @(_chunkSeq)};
            [self pushChunkToMain:bmChunk];
            if (_overlay.isVisible) [_overlay pushStatePayload:[self overlayPayloadWithChunk:bmChunk]];
        }
    }
    if (statusLabel.length > 0) {
        _statusText = statusLabel;
        _statusError = NO;
    }
    [self pushState];
}

- (void)selectDocumentChapterAtIndex:(NSInteger)idx {
    if (_docChapters.count < 2) return;
    if (idx < 0 || idx >= (NSInteger)_docChapters.count || idx == _docChapterIdx) return;
    _docChapterIdx = idx;
    _bookmarkWord = 0;
    _bookmarkRangeEnd = 0;
    [self saveReadingPositionForCurrentDoc];
    NSString *chText = _docChapters[idx][@"text"] ?: @"";
    NSString *chTitle = _docChapters[idx][@"title"] ?: @"";
    [self prepareTextForReading:chText revealOverlay:NO switchToReadTab:NO];
    _statusText = [NSString stringWithFormat:L(@"Kapitel %ld/%lu · %@", @"Chapter %ld/%lu · %@"),
                   (long)(idx + 1), (unsigned long)_docChapters.count, chTitle];
    _statusError = NO;
    [self pushState];
}

- (void)runDocImportTaskWithArgs:(NSArray<NSString *> *)args
                       stdinData:(NSData *)stdinData
                      generation:(NSUInteger)gen
                      completion:(void (^)(NSDictionary *res, NSString *err))completion {
    if (_importTask && _importTask.isRunning) {
        [_importTask terminate];
        _importTask = nil;
    }
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:venvPythonPath()];
    NSMutableArray<NSString *> *fullArgs = [@[@"-B", docImportScriptPath()] mutableCopy];
    [fullArgs addObjectsFromArray:args];
    task.arguments = fullArgs;
    NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
    env[@"PYTHONDONTWRITEBYTECODE"] = @"1";
    env[@"PYTHONUTF8"] = @"1";
    task.environment = env;

    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    NSPipe *inPipe = stdinData ? [NSPipe pipe] : nil;
    task.standardOutput = outPipe;
    task.standardError = errPipe;
    if (inPipe) task.standardInput = inPipe;

    _importTask = task;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *lerr = nil;
        if (![task launchAndReturnError:&lerr]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || s->_importGeneration != gen) return;
                s->_importTask = nil;
                completion(nil, lerr.localizedDescription ?: @"Import failed");
            });
            return;
        }
        if (inPipe && stdinData) {
            @try {
                [inPipe.fileHandleForWriting writeData:stdinData];
                [inPipe.fileHandleForWriting closeFile];
            } @catch (NSException *ex) { (void)ex; }
        }
        NSData *outData = [outPipe.fileHandleForReading readDataToEndOfFile];
        NSData *errData = [errPipe.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];

        NSDictionary *parsed = nil;
        if (outData.length > 0) {
            id obj = [NSJSONSerialization JSONObjectWithData:outData options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) parsed = obj;
        }
        NSString *errMsg = nil;
        if (parsed && ![parsed[@"ok"] boolValue]) {
            errMsg = [parsed[@"error"] isKindOfClass:[NSString class]] ? parsed[@"error"] : nil;
        }
        if (errMsg.length == 0 && (!parsed || task.terminationStatus != 0)) {
            NSString *rawErr = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding];
            errMsg = [rawErr stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (errMsg.length == 0) errMsg = L(@"Import fehlgeschlagen.", @"Import failed.");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s->_importGeneration != gen) return;
            s->_importTask = nil;
            completion((parsed && [parsed[@"ok"] boolValue]) ? parsed : nil, errMsg);
        });
    });
}

- (void)handleIncomingPayload:(NSDictionary *)payload revealOverlay:(BOOL)revealOverlay switchToReadTab:(BOOL)switchToReadTab {
    [self handleIncomingPayload:payload revealOverlay:revealOverlay switchToReadTab:switchToReadTab autoSpeak:NO];
}

- (void)handleIncomingPayload:(NSDictionary *)payload revealOverlay:(BOOL)revealOverlay switchToReadTab:(BOOL)switchToReadTab autoSpeak:(BOOL)autoSpeak {
    NSString *kind = [payload[@"kind"] isKindOfClass:[NSString class]] ? payload[@"kind"] : @"text";
    if ([kind isEqualToString:@"text"]) {
        NSString *txt = [payload[@"text"] isKindOfClass:[NSString class]] ? payload[@"text"] : @"";
        NSString *trimmed = [txt stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (isSingleHttpURLString(trimmed)) {
            kind = @"url";
            payload = @{@"kind": @"url", @"url": trimmed};
        } else {
            // Check if raw pasted text contains URLs, image filenames, or obvious web-ad lines -> clean gently
            BOOL hasWebNoise = ([trimmed rangeOfString:@"http://" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@"https://" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@".jpg" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@".png" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@".webp" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@"Cookies akzeptieren" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@"\nAnzeige\n" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                [trimmed rangeOfString:@"\nWerbung\n" options:NSCaseInsensitiveSearch].location != NSNotFound);
            if (!hasWebNoise) {
                if (_warmingUp) {
                    _importGeneration++;
                    _warmingUp = NO;
                }
                [self clearCurrentDocumentContext];
                if (autoSpeak) {
                    [self speakText:trimmed startWord:0 source:@"clipboardTab" overrideClone:nil fromOverlay:revealOverlay];
                } else {
                    [self prepareTextForReading:trimmed revealOverlay:revealOverlay switchToReadTab:switchToReadTab];
                }
                return;
            }
            kind = @"html";
            payload = @{@"kind": @"html", @"text": trimmed, @"html": @""};
        }
    }

    _importGeneration++;
    NSUInteger gen = _importGeneration;

    if ([kind isEqualToString:@"file"]) {
        NSString *path = [payload[@"path"] isKindOfClass:[NSString class]] ? payload[@"path"] : @"";
        NSString *ext = path.pathExtension.lowercaseString;
        NSString *fname = [path lastPathComponent];
        if ([ext isEqualToString:@"rtf"]) {
            BOOL wasWarming = _warmingUp;
            _warmingUp = NO;
            NSData *d = [NSData dataWithContentsOfFile:path];
            NSString *s = d.length > 0 ? [[[NSAttributedString alloc] initWithRTF:d documentAttributes:nil] string] : @"";
            if (s.length > 0) {
                [self clearCurrentDocumentContext];
                if (autoSpeak) {
                    [self speakText:s startWord:0 source:@"clipboardTab" overrideClone:nil fromOverlay:revealOverlay];
                } else {
                    [self prepareTextForReading:s revealOverlay:revealOverlay switchToReadTab:switchToReadTab];
                    _statusText = [NSString stringWithFormat:L(@"Importiert: %@", @"Imported: %@"), fname];
                    [self pushState];
                }
            } else if (wasWarming) {
                [self pushState];
            }
            return;
        }
        _warmingUp = YES;
        _statusError = NO;
        _statusText = [NSString stringWithFormat:L(@"Importiert %@…", @"Importing %@…"), fname];
        [self pushState];

        if ([ext isEqualToString:@"pdf"]) {
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSDictionary *res = extractNativePDFDocument(path);
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) s = weakSelf;
                    if (!s || s->_importGeneration != gen) return;
                    s->_warmingUp = NO;
                    if ([res[@"ok"] boolValue]) {
                        NSArray *chs = res[@"chapters"];
                        NSString *lbl = chs.count > 1
                            ? [NSString stringWithFormat:L(@"PDF geladen · %@ (%lu Kapitel)", @"PDF loaded · %@ (%lu chapters)"), fname, (unsigned long)chs.count]
                            : [NSString stringWithFormat:L(@"PDF geladen · %@", @"PDF loaded · %@"), fname];
                        [s applyImportedDocument:res docKey:sha256ShortHex([@"file:" stringByAppendingString:path]) revealOverlay:revealOverlay switchToReadTab:switchToReadTab statusLabel:lbl];
                        if (autoSpeak && s->_sessionText.length > 0) {
                            [s speakText:s->_sessionText startWord:MAX(0, s->_bookmarkWord) source:@"tab" overrideClone:nil fromOverlay:revealOverlay];
                        }
                    } else {
                        s->_statusError = YES;
                        s->_statusText = res[@"error"] ?: L(@"PDF-Import fehlgeschlagen.", @"PDF import failed.");
                        [s pushState];
                    }
                });
            });
            return;
        }

        __weak typeof(self) weakSelf = self;
        [self runDocImportTaskWithArgs:@[@"--file", path] stdinData:nil generation:gen completion:^(NSDictionary *res, NSString *err) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_warmingUp = NO;
            if (res) {
                NSArray *chs = res[@"chapters"];
                NSString *lbl = chs.count > 1
                    ? [NSString stringWithFormat:L(@"Dokument geladen · %@ (%lu Kapitel)", @"Document loaded · %@ (%lu chapters)"), fname, (unsigned long)chs.count]
                    : [NSString stringWithFormat:L(@"Dokument geladen · %@", @"Document loaded · %@"), fname];
                [s applyImportedDocument:res docKey:sha256ShortHex([@"file:" stringByAppendingString:path]) revealOverlay:revealOverlay switchToReadTab:switchToReadTab statusLabel:lbl];
                if (autoSpeak && s->_sessionText.length > 0) {
                    [s speakText:s->_sessionText startWord:MAX(0, s->_bookmarkWord) source:@"tab" overrideClone:nil fromOverlay:revealOverlay];
                }
            } else {
                s->_statusError = YES;
                s->_statusText = err ?: L(@"Dokument-Import fehlgeschlagen.", @"Document import failed.");
                [s pushState];
            }
        }];
        return;
    }

    if ([kind isEqualToString:@"url"]) {
        NSString *urlStr = [payload[@"url"] isKindOfClass:[NSString class]] ? payload[@"url"] : @"";
        NSURL *u = [NSURL URLWithString:urlStr];
        NSString *host = u.host ?: urlStr;
        _warmingUp = YES;
        _statusError = NO;
        _statusText = [NSString stringWithFormat:L(@"Lädt Artikel werbefrei (%@)…", @"Fetching article ad-free (%@)…"), host];
        [self pushState];

        __weak typeof(self) weakSelf = self;
        [self runDocImportTaskWithArgs:@[@"--url", urlStr] stdinData:nil generation:gen completion:^(NSDictionary *res, NSString *err) {
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_warmingUp = NO;
            if (res) {
                NSString *lbl = [NSString stringWithFormat:L(@"Artikel geladen (%@ · werbefrei)", @"Article loaded (%@ · ad-free)"), host];
                [s applyImportedDocument:res docKey:sha256ShortHex([@"url:" stringByAppendingString:urlStr]) revealOverlay:revealOverlay switchToReadTab:switchToReadTab statusLabel:lbl];
                if (autoSpeak && s->_sessionText.length > 0) {
                    [s speakText:s->_sessionText startWord:MAX(0, s->_bookmarkWord) source:@"tab" overrideClone:nil fromOverlay:revealOverlay];
                }
            } else {
                // Keep previous text untouched on cookie wall / paywall / fetch error!
                s->_statusError = YES;
                s->_statusText = err ?: L(@"Artikel konnte nicht geladen werden.", @"Could not fetch article.");
                [s pushState];
            }
        }];
        return;
    }

    if ([kind isEqualToString:@"html"]) {
        NSString *rawText = [payload[@"text"] isKindOfClass:[NSString class]] ? payload[@"text"] : @"";
        NSString *rawHtml = [payload[@"html"] isKindOfClass:[NSString class]] ? payload[@"html"] : @"";
        NSData *inData = [NSJSONSerialization dataWithJSONObject:@{@"text": rawText, @"html": rawHtml} options:0 error:nil];
        _warmingUp = YES;
        [self pushState];
        __weak typeof(self) weakSelf = self;
        [self runDocImportTaskWithArgs:@[@"--clean-text"] stdinData:inData generation:gen completion:^(NSDictionary *res, NSString *err) {
            (void)err;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            s->_warmingUp = NO;
            NSString *cleaned = (res && [res[@"text"] isKindOfClass:[NSString class]]) ? res[@"text"] : rawText;
            if (cleaned.length == 0) cleaned = rawText;
            [s clearCurrentDocumentContext];
            if (autoSpeak) {
                [s speakText:cleaned startWord:0 source:@"clipboardTab" overrideClone:nil fromOverlay:revealOverlay];
            } else {
                [s prepareTextForReading:cleaned revealOverlay:revealOverlay switchToReadTab:switchToReadTab];
                s->_statusText = L(@"Webtext bereinigt & bereit · Klick oder ⌘↩", @"Web text cleaned & ready · Click or ⌘↩");
                s->_statusError = NO;
                [s pushState];
            }
        }];
    }
}

- (void)importDocumentFromPanel {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.title = L(@"Dokument importieren (PDF, EPUB, MD, TXT)", @"Import Document (PDF, EPUB, MD, TXT)");
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = NO;
    if (@available(macOS 11.0, *)) {
        NSMutableArray<UTType *> *types = [@[UTTypePDF, UTTypePlainText, UTTypeRTF] mutableCopy];
        UTType *epubT = [UTType typeWithFilenameExtension:@"epub"];
        UTType *mdT = [UTType typeWithFilenameExtension:@"md"];
        if (epubT) [types addObject:epubT];
        if (mdT) [types addObject:mdT];
        panel.allowedContentTypes = types;
    }
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK || !panel.URL) return;
        [self handleIncomingPayload:@{@"kind": @"file", @"path": panel.URL.path} revealOverlay:NO switchToReadTab:YES];
    }];
}

- (UInt32)toggleHotKeyCode {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [d objectForKey:kHotKeyToggleCodeKey] ? (UInt32)[d integerForKey:kHotKeyToggleCodeKey] : kDefaultToggleHotKeyCode;
}
- (UInt32)toggleHotKeyMods {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [d objectForKey:kHotKeyToggleModsKey] ? (UInt32)[d integerForKey:kHotKeyToggleModsKey] : kDefaultToggleHotKeyMods;
}
- (UInt32)prepareHotKeyCode {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [d objectForKey:kHotKeyPrepareCodeKey] ? (UInt32)[d integerForKey:kHotKeyPrepareCodeKey] : kDefaultPrepareHotKeyCode;
}
- (UInt32)prepareHotKeyMods {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [d objectForKey:kHotKeyPrepareModsKey] ? (UInt32)[d integerForKey:kHotKeyPrepareModsKey] : kDefaultPrepareHotKeyMods;
}
- (NSString *)toggleHotKeyLabel {
    return formatCarbonHotKey([self toggleHotKeyCode], [self toggleHotKeyMods]);
}
- (NSString *)prepareHotKeyLabel {
    return formatCarbonHotKey([self prepareHotKeyCode], [self prepareHotKeyMods]);
}

- (void)pollSelectionPasteboardBefore:(NSInteger)beforeChange
                                saved:(NSArray<NSDictionary<NSPasteboardType, NSData *> *> *)saved
                         attemptsLeft:(NSInteger)attemptsLeft
                           completion:(void (^)(NSDictionary *payload))completion {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    if (pb.changeCount != beforeChange) {
        NSDictionary *captured = extractPayloadFromPasteboard(pb);
        restorePasteboard(pb, saved);
        _lastConsumedPasteboardChangeCount = pb.changeCount;
        _capturingSelection = NO;
        if (completion) completion(captured);
        return;
    }
    if (attemptsLeft <= 0) {
        _capturingSelection = NO;
        if (completion) completion(nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.015 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        [s pollSelectionPasteboardBefore:beforeChange saved:saved attemptsLeft:(attemptsLeft - 1) completion:completion];
    });
}

- (void)captureExternalSelectionAsyncWithCompletion:(void (^)(NSDictionary *payload))completion {
    if (_capturingSelection || [self isMainWindowFrontmost] || !AXIsProcessTrusted()) {
        if (completion) completion(nil);
        return;
    }
    // Tier 1 (<2 ms, zero clipboard touch): native macOS Accessibility API
    NSString *axText = captureAXSelectedText();
    if (axText.length > 0) {
        if (completion) completion(@{@"kind": @"text", @"text": axText});
        return;
    }
    // Tier 2 (universal fallback for Firefox, PDFs, Electron): wait briefly for hotkey modifiers
    // to clear, snapshot clipboard, send isolated Cmd+C via Private event source, restore clipboard.
    _capturingSelection = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const CGEventFlags heldMask = (kCGEventFlagMaskAlternate | kCGEventFlagMaskShift | kCGEventFlagMaskControl);
        for (int i = 0; i < 9; i++) {
            if ((CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) & heldMask) == 0) break;
            usleep(10000);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            if ([s isMainWindowFrontmost]) {
                s->_capturingSelection = NO;
                if (completion) completion(nil);
                return;
            }
            NSPasteboard *pb = [NSPasteboard generalPasteboard];
            NSArray *saved = snapshotPasteboard(pb);
            NSInteger beforeChange = pb.changeCount;
            postPrivateSyntheticCopy();
            [s pollSelectionPasteboardBefore:beforeChange saved:saved attemptsLeft:10 completion:completion];
        });
    });
}

- (void)runGlobalToggleFallback {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    NSInteger curChange = pb.changeCount;
    BOOL hasFreshExternalCopy = (![self isMainWindowFrontmost] && curChange != _lastConsumedPasteboardChangeCount);
    if (hasFreshExternalCopy) {
        NSDictionary *payload = extractPayloadFromPasteboard(pb);
        if (payload) {
            _lastConsumedPasteboardChangeCount = curChange;
            BOOL revealHUD = ![[self selectedOverlayVisibility] isEqualToString:@"off"];
            [self handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:YES];
            return;
        }
    }
    if (_sessionText.length > 0) {
        NSInteger startW = MAX(0, _bookmarkWord);
        [self speakText:_sessionText startWord:startW source:(_sessionSource ?: @"tab") overrideClone:_sessionClone fromOverlay:_overlay.isVisible];
    } else {
        NSDictionary *payload = extractPayloadFromPasteboard(pb);
        if (payload) {
            _lastConsumedPasteboardChangeCount = curChange;
            BOOL revealHUD = ![[self selectedOverlayVisibility] isEqualToString:@"off"];
            [self handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:YES];
        }
    }
}

- (void)handleGlobalHotKeyId:(UInt32)hotKeyId {
    if (hotKeyId == 1) {
        // Prepare selected text (if Accessibility granted) or clipboard in Reader & Floating HUD
        if (![self isMainWindowFrontmost] && AXIsProcessTrusted()) {
            __weak typeof(self) weakSelf = self;
            [self captureExternalSelectionAsyncWithCompletion:^(NSDictionary *payload) {
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                if (payload) {
                    BOOL revealHUD = ![s isMainWindowFrontmost] || [[s selectedOverlayVisibility] isEqualToString:@"always"] || s->_overlay.isVisible;
                    [s handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:NO];
                } else {
                    [s prepareClipboardForReading:nil];
                }
            }];
            return;
        }
        [self prepareClipboardForReading:nil];
        return;
    }
    if (hotKeyId == 2) {
        // Stop immediately if speaking; else capture selected text (Weg 1), fresh clipboard, or resume session.
        if (_speaking) {
            [self stopSpeakingAtWord:-1];
            return;
        }
        if (![self isMainWindowFrontmost] && AXIsProcessTrusted()) {
            __weak typeof(self) weakSelf = self;
            [self captureExternalSelectionAsyncWithCompletion:^(NSDictionary *payload) {
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                if (payload) {
                    BOOL revealHUD = ![[s selectedOverlayVisibility] isEqualToString:@"off"];
                    [s handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:YES];
                } else {
                    [s runGlobalToggleFallback];
                }
            }];
            return;
        }
        [self runGlobalToggleFallback];
    }
}

- (BOOL)registerCarbonHotKeysToggleCode:(UInt32)tCode toggleMods:(UInt32)tMods prepareCode:(UInt32)pCode prepareMods:(UInt32)pMods {
    if (!_hotKeyHandlerRef) {
        EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
        if (InstallEventHandler(GetApplicationEventTarget(), &kittenGlobalHotKeyHandler, 1, &spec, (__bridge void *)self, &_hotKeyHandlerRef) != noErr) {
            _hotKeyHandlerRef = NULL;
            return NO;
        }
    }
    if (_hotKeyPrepareRef) { UnregisterEventHotKey(_hotKeyPrepareRef); _hotKeyPrepareRef = NULL; }
    if (_hotKeyToggleSpeakRef) { UnregisterEventHotKey(_hotKeyToggleSpeakRef); _hotKeyToggleSpeakRef = NULL; }

    EventHotKeyID idPrepare = { 'KTNR', 1 };
    OSStatus stPrep = RegisterEventHotKey(pCode, pMods, idPrepare, GetApplicationEventTarget(), 0, &_hotKeyPrepareRef);
    EventHotKeyID idToggle = { 'KTNR', 2 };
    OSStatus stTog = RegisterEventHotKey(tCode, tMods, idToggle, GetApplicationEventTarget(), 0, &_hotKeyToggleSpeakRef);
    return (stPrep == noErr && stTog == noErr);
}

- (void)installGlobalHotKeys {
    [self registerCarbonHotKeysToggleCode:[self toggleHotKeyCode]
                               toggleMods:[self toggleHotKeyMods]
                              prepareCode:[self prepareHotKeyCode]
                              prepareMods:[self prepareHotKeyMods]];
}

- (void)saveGlobalHotKeysToggleCode:(UInt32)tCode toggleMods:(UInt32)tMods prepareCode:(UInt32)pCode prepareMods:(UInt32)pMods closeModal:(BOOL)closeModal {
    const UInt32 reqMask = (cmdKey | optionKey | controlKey);
    if ((tMods & reqMask) == 0 || (pMods & reqMask) == 0) {
        [self pushFeedback:@"shortcuts-feedback"
                      text:L(@"Bitte mindestens ⌥, ⌘ oder ⌃ zusammen mit einer Taste wählen.", @"Use at least ⌥, ⌘, or ⌃ together with a key.")
                   isError:YES];
        return;
    }
    if (isReservedGlobalHotKey(tCode, tMods) || isReservedGlobalHotKey(pCode, pMods)) {
        [self pushFeedback:@"shortcuts-feedback"
                      text:L(@"Dieses Kürzel ist für macOS oder App-Funktionen reserviert. Nutze z. B. ⌥⇧… oder ⌃⌥….",
                             @"This shortcut is reserved by macOS or app actions. Use e.g. ⌥⇧… or ⌃⌥….")
                   isError:YES];
        return;
    }
    if (tCode == pCode && tMods == pMods) {
        [self pushFeedback:@"shortcuts-feedback"
                      text:L(@"Beide globalen Kürzel müssen sich unterscheiden.", @"Both global shortcuts must be different.")
                   isError:YES];
        return;
    }
    UInt32 oldTCode = [self toggleHotKeyCode], oldTMods = [self toggleHotKeyMods];
    UInt32 oldPCode = [self prepareHotKeyCode], oldPMods = [self prepareHotKeyMods];
    if (![self registerCarbonHotKeysToggleCode:tCode toggleMods:tMods prepareCode:pCode prepareMods:pMods]) {
        [self registerCarbonHotKeysToggleCode:oldTCode toggleMods:oldTMods prepareCode:oldPCode prepareMods:oldPMods];
        [self pushFeedback:@"shortcuts-feedback"
                      text:L(@"Kürzel wird bereits vom System oder einer anderen App belegt.", @"Shortcut is already reserved by macOS or another app.")
                   isError:YES];
        return;
    }
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setInteger:(NSInteger)tCode forKey:kHotKeyToggleCodeKey];
    [d setInteger:(NSInteger)tMods forKey:kHotKeyToggleModsKey];
    [d setInteger:(NSInteger)pCode forKey:kHotKeyPrepareCodeKey];
    [d setInteger:(NSInteger)pMods forKey:kHotKeyPrepareModsKey];
    NSString *togStr = formatCarbonHotKey(tCode, tMods);
    NSString *prepStr = formatCarbonHotKey(pCode, pMods);
    [self buildStatusItem];
    if (!_speaking && !_busy) {
        _statusError = NO;
        _statusText = [NSString stringWithFormat:L(@"Kürzel aktiv: %@ (Vorlesen) · %@ (Overlay)", @"Shortcuts active: %@ (Speak) · %@ (Overlay)"), togStr, prepStr];
    }
    [self pushState];
    if (!closeModal) {
        [self pushFeedback:@"shortcuts-feedback"
                      text:[NSString stringWithFormat:L(@"Standard wiederhergestellt: %@ · %@", @"Defaults restored: %@ · %@"), togStr, prepStr]
                   isError:NO];
    }
    NSString *js = [NSString stringWithFormat:@"window.__kittenShortcutsSaved && window.__kittenShortcutsSaved(true, %@);", closeModal ? @"true" : @"false"];
    runOnMainSyncOrAsync(^{
        [self->_webView evaluateJavaScript:js completionHandler:nil];
    });
}

- (void)openAccessibilitySettingsWithPrompt:(BOOL)prompt {
    if (prompt) {
        NSDictionary *opts = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
    }
    NSURL *u = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (u) [[NSWorkspace sharedWorkspace] openURL:u];
}

- (void)openSystemKeyboardShortcuts {
    NSURL *u = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts"];
    if (!u || ![[NSWorkspace sharedWorkspace] openURL:u]) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.Keyboard-Settings.extension"]];
    }
}

- (void)uninstallGlobalHotKeys {
    if (_hotKeyPrepareRef) { UnregisterEventHotKey(_hotKeyPrepareRef); _hotKeyPrepareRef = NULL; }
    if (_hotKeyToggleSpeakRef) { UnregisterEventHotKey(_hotKeyToggleSpeakRef); _hotKeyToggleSpeakRef = NULL; }
    if (_hotKeyHandlerRef) { RemoveEventHandler(_hotKeyHandlerRef); _hotKeyHandlerRef = NULL; }
}

- (void)overlayDidReceiveDroppedPayload:(NSDictionary *)payload {
    [self handleIncomingPayload:payload revealOverlay:YES switchToReadTab:NO];
}

- (void)overlayDidReceiveDroppedText:(NSString *)text {
    [self handleIncomingPayload:@{@"kind": @"text", @"text": text ?: @""} revealOverlay:YES switchToReadTab:NO];
}

- (void)overlayDidRequestPrepareClipboard {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    _lastConsumedPasteboardChangeCount = pb.changeCount;
    NSDictionary *payload = extractPayloadFromPasteboard(pb);
    if (payload) {
        [self handleIncomingPayload:payload revealOverlay:YES switchToReadTab:NO autoSpeak:NO];
    } else {
        [self prepareTextForReading:@"" revealOverlay:YES switchToReadTab:NO];
    }
}

- (void)overlayDidRequestOpenMain {
    [self showWindow:nil];
}

- (void)overlayDidRequestContextMenu:(NSDictionary *)payload inWebView:(WKWebView *)webView {
    [self showContextMenuWithPayload:payload inWebView:webView fromOverlay:YES];
}

- (NSString *)buildSystemDiagnosticsText {
    NSString *osVer = NSProcessInfo.processInfo.operatingSystemVersionString ?: @"macOS";
    NSDictionary *hw = [_engineStatus[@"hardware"] isKindOfClass:[NSDictionary class]] ? _engineStatus[@"hardware"] : nil;
    NSString *hwStr = hw[@"chip"]
        ? [NSString stringWithFormat:@"%@ · %@ GB", hw[@"chip"], hw[@"ramGB"] ?: @"?"]
        : @"Apple Silicon";
    NSString *mid = [self selectedModelId];
    NSString *repo = backingRepoIdForModel(mid);
    NSString *qual = [self selectedQualityForModel:repo lang:[self selectedSpeechLang]];
    BOOL activeWorker = [_engineStatus[@"workerActive"] boolValue];
    NSString *workerStr = activeWorker
        ? [NSString stringWithFormat:@"Active (%@)", _engineStatus[@"workerModel"] ?: @""]
        : @"Idle (0 MB)";
    return [NSString stringWithFormat:
        @"KittenReader v%@ (arm64)\nmacOS: %@\nHardware: %@\nModel: %@ (Quality: %@, Normalize: %@)\nEngine: kittenml %@ · Python %@\nAudio Worker: AVAudioEngine · %@",
        kAppVersion, osVer, hwStr, [self activeDisplayModelName], qual,
        [self modelNormalizeEnabled] ? @"ON" : @"OFF",
        _installedKittenML ?: @"?", _pythonVersion ?: @"?", workerStr];
}

- (void)selectModelById:(NSString *)mid {
    if (mid.length == 0) return;
    if (!confirmModelLicenseIfNeeded(mid)) { [self pushState]; return; }
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:mid forKey:kModelIdKey];
    if ([mid isEqualToString:kCustomCloneModelId]) {
        NSArray *clones = [self clonedVoices];
        if (clones.count > 0 && ![self activeClonedVoice]) [d setObject:clones[0][@"id"] forKey:kActiveCloneIdKey];
    } else {
        [d removeObjectForKey:kActiveCloneIdKey];
    }
    [self syncReadyStatusIfIdle];
    [self pushState];
}

- (void)downloadModelById:(NSString *)mid {
    if (mid.length == 0) return;
    if ([mid isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil) return;
    if (_downloadTask && _downloadTask.isRunning) return;
    if (!confirmModelLicenseIfNeeded(mid)) return;
    NSString *repo = backingRepoIdForModel(mid);
    NSString *displayName = [self modelInfoForId:mid][@"name"] ?: repo;
    _downloadGen++;
    NSUInteger myDlGen = _downloadGen;
    _busy = YES;
    _downloadCancelled = NO;
    _downloadingModelId = mid;
    _downloadProgress = @{@"doneBytes": @0, @"totalBytes": @0, @"bps": @0, @"pct": @0};
    _statusError = NO;
    _statusText = [NSString stringWithFormat:L(@"Lädt %@ herunter…", @"Downloading %@…"), displayName];
    [self pushState];

    NSString *lang = clampedLanguageCode([self selectedSpeechLang], languagesForModel(mid));
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:venvPythonPath()];
        task.arguments = @[@"-B", ttsServerScriptPath(), @"--download-stream", repo, lang];
        NSPipe *outPipe = [NSPipe pipe];
        NSPipe *errPipe = [NSPipe pipe];
        task.standardOutput = outPipe;
        task.standardError = errPipe;
        dispatch_sync(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s && s->_downloadGen == myDlGen) s->_downloadTask = task;
        });
        NSError *lerr = nil;
        if (![task launchAndReturnError:&lerr]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || s->_downloadGen != myDlGen) return;
                s->_downloadTask = nil;
                s->_busy = NO;
                s->_downloadingModelId = nil;
                s->_downloadProgress = nil;
                s->_statusError = YES;
                s->_statusText = lerr.localizedDescription ?: @"Launch error";
                [s pushState];
            });
            return;
        }

        NSFileHandle *fh = outPipe.fileHandleForReading;
        NSMutableData *buf = [NSMutableData data];
        NSString *streamErr = nil;
        while (YES) {
            NSData *chunk = [fh availableData];
            if (chunk.length == 0) break;
            [buf appendData:chunk];
            while (YES) {
                NSRange nl = [buf rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, buf.length)];
                if (nl.location == NSNotFound) break;
                NSData *lineData = [buf subdataWithRange:NSMakeRange(0, nl.location)];
                [buf replaceBytesInRange:NSMakeRange(0, nl.location + 1) withBytes:NULL length:0];
                NSString *line = [[NSString alloc] initWithData:lineData encoding:NSUTF8StringEncoding];
                if ([line hasPrefix:@"PROG\t"]) {
                    NSArray<NSString *> *p = [line componentsSeparatedByString:@"\t"];
                    if (p.count >= 5) {
                        NSDictionary *prog = @{
                            @"doneBytes": @([p[1] longLongValue]),
                            @"totalBytes": @([p[2] longLongValue]),
                            @"bps": @([p[3] longLongValue]),
                            @"pct": @([p[4] integerValue])
                        };
                        dispatch_async(dispatch_get_main_queue(), ^{
                            __strong typeof(weakSelf) s = weakSelf;
                            if (!s || s->_downloadGen != myDlGen || s->_downloadCancelled || !s->_downloadingModelId) return;
                            s->_downloadProgress = prog;
                            [s pushState];
                        });
                    }
                } else if ([line hasPrefix:@"ERR\t"]) {
                    streamErr = [line substringFromIndex:4];
                }
            }
        }
        [task waitUntilExit];
        int code = task.terminationStatus;
        NSData *errData = nil;
        @try { errData = [errPipe.fileHandleForReading readDataToEndOfFileAndReturnError:nil]; } @catch (NSException *ex) { (void)ex; }
        NSString *stderrStr = [[[NSString alloc] initWithData:(errData ?: [NSData data]) encoding:NSUTF8StringEncoding] ?: @""
                               stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s->_downloadGen != myDlGen) return;
            s->_downloadTask = nil;
            if (s->_downloadCancelled) {
                s->_downloadCancelled = NO;
                return;
            }
            s->_busy = NO;
            s->_downloadingModelId = nil;
            s->_downloadProgress = nil;
            s->_statusError = (code != 0);
            NSString *errMsg = (streamErr.length > 0) ? streamErr : (stderrStr.length > 0 ? stderrStr : @"Download failed");
            s->_statusText = (code == 0)
                ? [NSString stringWithFormat:L(@"%@ erfolgreich installiert", @"%@ installed"), displayName]
                : [NSString stringWithFormat:L(@"Fehler: %@", @"Error: %@"), errMsg];
            [s probeEngineStatus:nil];
            [s pushState];
        });
    });
}

- (void)uninstallModelById:(NSString *)mid {
    if (mid.length == 0) return;
    if ([mid isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil) return;
    NSString *repo = backingRepoIdForModel(mid);
    NSString *displayName = [self modelInfoForId:mid][@"name"] ?: repo;
    NSString *cacheDir = hfCacheDirForRepo(repo);
    if (!cacheDir) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithFormat:L(@"%@ deinstallieren?", @"Uninstall %@?"), displayName];
    BOOL sharedTernary = [repo isEqualToString:@"KittenML/kitten-tts-2"];
    alert.informativeText = sharedTernary
        ? L(@"Ternary und Custom (Voice Cloning) nutzen denselben Modell-Cache. Die lokalen Modell-Dateien werden gelöscht und können jederzeit wieder heruntergeladen werden.",
            @"Ternary and Custom (Voice Cloning) share this model cache. Local model files will be deleted and can be re-downloaded anytime.")
        : L(@"Die lokalen Modell-Dateien werden gelöscht. Das Modell bleibt in der Standard-Auswahl sichtbar und kann jederzeit wieder heruntergeladen werden.",
            @"Local model files will be deleted. The model remains visible in the default list to re-download anytime.");
    [alert addButtonWithTitle:L(@"Deinstallieren", @"Uninstall")];
    [alert addButtonWithTitle:L(@"Abbrechen", @"Cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    _busy = YES;
    _statusText = [NSString stringWithFormat:L(@"Deinstalliert %@…", @"Uninstalling %@…"), displayName];
    [self pushState];
    BOOL wasKitten2 = isKitten2Repo(repo);
    NSArray<NSDictionary *> *modelsSnapshot = [self allModels];
    [self runKittenArgs:@[@"--unload", @"--model", repo] stdinText:nil completion:^(int code, NSString *err) {
        (void)code; (void)err;
        NSError *rmErr = nil;
        BOOL removed = removeHFCacheRepoSafely(cacheDir, &rmErr);
        if (removed && wasKitten2) removeChatterboxCacheIfUnused(modelsSnapshot, repo);
        self->_busy = NO;
        self->_statusError = (!removed && rmErr != nil);
        self->_statusText = (!removed && rmErr) ? rmErr.localizedDescription
            : [NSString stringWithFormat:L(@"%@ deinstalliert (jederzeit wieder ladbar)", @"%@ uninstalled (re-downloadable anytime)"), displayName];
        [self probeEngineStatus:nil];
        [self pushState];
    }];
}

- (void)openKittenModelsCacheInFinder {
    NSArray<NSURL *> *owned = ownedHFCacheURLs([self customModels]);
    if (owned.count > 0) {
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:owned];
        return;
    }
    NSString *hubDir = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:hubDir]) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:hubDir]];
    } else if (bundledNanoDir() != nil) {
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:bundledNanoDir()]]];
    }
}

- (void)resetSettingsToDefaults {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = L(@"Einstellungen auf Standard zurücksetzen?", @"Reset settings to defaults?");
    alert.informativeText = L(
        @"Farbschema, Modus, Sprache, Modell-Auswahl, Tempo, Satzpause, Overlay, Export-Optionen, Lesepositionen und globale Tastenkürzel werden auf die Werkseinstellungen zurückgesetzt.\n\nHeruntergeladene Modelle und deine gespeicherten Stimmen bleiben erhalten.",
        @"Color scheme, mode, language, selected model, speed, sentence pause, overlay, export options, reading positions and global shortcuts will be restored to factory defaults.\n\nDownloaded models and your saved voices remain intact."
    );
    NSButton *resetBtn = [alert addButtonWithTitle:L(@"Zurücksetzen", @"Reset")];
    resetBtn.hasDestructiveAction = YES;
    [alert addButtonWithTitle:L(@"Abbrechen", @"Cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;

    if (_speaking) [self stopSpeakingAtWord:-1];
    _paused = NO;
    _prepared = NO;
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    [self cancelOverlayAutoHide];

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSArray<NSString *> *keysToReset = @[
        kUILangKey, kAppearanceKey, kThemeKey, kHideHairlinesKey,
        kAutoUpdateKey, kLastUpdateTsKey, kLastLatestVerKey, kAppGitHubRepoKey,
        kOverlayOnKey, kOverlayVisKey, kOverlayPosKey, kOverlayModeKey, kOverlayEndKey,
        kModelIdKey, kSpeechLangKey, kVoiceKey, kSpeedKey, kSentencePauseKey,
        kModelQualityMapKey, kModelNormalizeKey, kIdleTtlKey,
        kReaderFontSizeKey, kExportFormatKey, kExportLufsKey, kDocPositionsKey,
        kHotKeyToggleCodeKey, kHotKeyToggleModsKey, kHotKeyPrepareCodeKey, kHotKeyPrepareModsKey,
        kActiveCloneIdKey, @"KittenAccent"
    ];
    for (NSString *k in keysToReset) [d removeObjectForKey:k];
    [d synchronize];

    [_overlay resetCustomOrigin];
    [self registerCarbonHotKeysToggleCode:kDefaultToggleHotKeyCode
                               toggleMods:kDefaultToggleHotKeyMods
                              prepareCode:kDefaultPrepareHotKeyCode
                              prepareMods:kDefaultPrepareHotKeyMods];
    [self buildMainMenu];
    [self buildStatusItem];
    [self applyAppearance];
    [self updateOverlayVisibilityForWindowState];
    [self hydrateCachedUpdateState];
    _updateState[@"message"] = @"";
    _updateState[@"error"] = @"";
    [self applyIdleTtlToDaemon:nil];
    if (!_busy) {
        _statusError = NO;
        _statusText = L(@"Einstellungen auf Standard zurückgesetzt", @"Settings restored to defaults");
    }
    [self pushState];
}

- (void)deleteCustomModelById:(NSString *)mid {
    if (mid.length == 0) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSMutableArray *custom = [[self customModels] mutableCopy];
    [custom filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *it, NSDictionary *b) { (void)b; return ![it[@"id"] isEqualToString:mid]; }]];
    [d setObject:custom forKey:kCustomModelsKey];
    if ([[self selectedModelId] isEqualToString:mid]) [d setObject:@"KittenML/kitten-tts-2-nano" forKey:kModelIdKey];
    [self syncReadyStatusIfIdle];
    [self pushState];
}

- (void)toggleCloneById:(NSString *)cid {
    if (cid.length == 0) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([[d stringForKey:kActiveCloneIdKey] isEqualToString:cid]) {
        [d removeObjectForKey:kActiveCloneIdKey];
        [d setObject:@"KittenML/kitten-tts-2-nano" forKey:kModelIdKey];
    } else {
        [d setObject:cid forKey:kActiveCloneIdKey];
        [d setObject:kCustomCloneModelId forKey:kModelIdKey];
    }
    [self syncReadyStatusIfIdle];
    [self pushState];
}

- (void)testCloneById:(NSString *)cid {
    for (NSDictionary *c in [self clonedVoices]) {
        if ([c[@"id"] isEqualToString:cid]) {
            [self speakText:L(@"Hallo, dies ist ein Test deiner geklonten Stimme.", @"Hello, this is a test of your cloned voice.") overrideClone:c];
            break;
        }
    }
}

- (void)deleteCloneById:(NSString *)cid {
    if (_busy || _speaking || cid.length == 0) return;
    NSDictionary *target = nil;
    for (NSDictionary *it in [self clonedVoices]) {
        if ([it[@"id"] isEqualToString:cid]) { target = it; break; }
    }
    if (!target) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithFormat:L(@"Stimme „%@“ löschen?", @"Delete voice \"%@\"?"), target[@"name"] ?: @""];
    BOOL owned = isOwnedVoiceSamplePath(target[@"audioPath"]);
    alert.informativeText = owned
        ? L(@"Die gespeicherte Stimme und ihre lokale Mikrofon-Aufnahme werden dauerhaft entfernt.",
            @"The saved voice and its local microphone recording will be permanently deleted.")
        : L(@"Die gespeicherte Stimme wird aus KittenReader entfernt (deine Original-Audiodatei bleibt unberührt).",
            @"The saved voice will be removed from KittenReader (your original audio file stays untouched).");
    [alert addButtonWithTitle:L(@"Löschen", @"Delete")];
    [alert addButtonWithTitle:L(@"Abbrechen", @"Cancel")];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSMutableArray *clones = [[self clonedVoices] mutableCopy];
    if (owned) {
        [[NSFileManager defaultManager] removeItemAtPath:target[@"audioPath"] error:nil];
    }
    [clones filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *it, NSDictionary *b) { (void)b; return ![it[@"id"] isEqualToString:cid]; }]];
    [d setObject:clones forKey:kClonedVoicesKey];
    if ([[d stringForKey:kActiveCloneIdKey] isEqualToString:cid]) {
        [d removeObjectForKey:kActiveCloneIdKey];
        [d setObject:@"KittenML/kitten-tts-2-nano" forKey:kModelIdKey];
    }
    [self syncReadyStatusIfIdle];
    [self pushState];
}

- (void)showContextMenuWithPayload:(NSDictionary *)payload inWebView:(WKWebView *)webView fromOverlay:(BOOL)fromOverlay {
    if (!webView || !webView.window || ![payload isKindOfClass:[NSDictionary class]]) return;
    NSString *kind = [payload[@"kind"] isKindOfClass:[NSString class]] ? payload[@"kind"] : @"";
    if (kind.length == 0) return;

    NSPoint pt = [webView convertPoint:webView.window.mouseLocationOutsideOfEventStream fromView:nil];
    NSMenu *menu = [[NSMenu alloc] init];
    menu.autoenablesItems = NO;
    NSEventModifierFlags cmdMod = NSEventModifierFlagCommand;
    NSString *togKeyEq = cocoaKeyEquivalentForCarbonKeyCode([self toggleHotKeyCode]);
    NSEventModifierFlags togMods = cocoaModifiersFromCarbonMods([self toggleHotKeyMods]);
    NSString *prepKeyEq = cocoaKeyEquivalentForCarbonKeyCode([self prepareHotKeyCode]);
    NSEventModifierFlags prepMods = cocoaModifiersFromCarbonMods([self prepareHotKeyMods]);
    __weak typeof(self) weakSelf = self;

    if ([kind isEqualToString:@"readerSelection"]) {
        NSString *selText = [payload[@"selectedText"] isKindOfClass:[NSString class]] ? payload[@"selectedText"] : @"";
        if (selText.length == 0) return;
        addContextBlockItem(menu, L(@"Auswahl vorlesen", @"Read Selection"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s speakText:selText startWord:0 source:@"selection" overrideClone:nil fromOverlay:fromOverlay];
        });
        addContextBlockItem(menu, L(@"Auswahl als Audio exportieren…", @"Export Selection as Audio…"), @"", 0, !_busy, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            [s showWindow:nil];
            [s exportAudioForText:selText format:[s selectedExportFormat] normalizeLufs:[s exportLufsEnabled]];
        });
        [menu addItem:[NSMenuItem separatorItem]];
        addContextBlockItem(menu, L(@"Kopieren", @"Copy"), @"c", cmdMod, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            copyStringToPasteboard(selText);
            if (s) s->_lastConsumedPasteboardChangeCount = [NSPasteboard generalPasteboard].changeCount;
        });
        NSString *lookup = cleanLookupTerm(selText);
        if (lookup.length > 0) {
            addContextBlockItem(menu, L(@"Nachschlagen", @"Look Up"), @"", 0, YES, ^{
                showNativeLookUpInWebView(webView, lookup, pt);
            });
        }
    } else if ([kind isEqualToString:@"readerWord"]) {
        NSInteger wi = MAX(0, [payload[@"wordIndex"] integerValue]);
        NSInteger sentStart = payload[@"sentenceStart"] ? MAX(0, [payload[@"sentenceStart"] integerValue]) : wi;
        NSString *wordText = [payload[@"wordText"] isKindOfClass:[NSString class]] ? payload[@"wordText"] : @"";
        NSString *sentText = [payload[@"sentenceText"] isKindOfClass:[NSString class]] ? payload[@"sentenceText"] : @"";

        addContextBlockItem(menu, L(@"Ab hier vorlesen", @"Read from Here"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            if (fromOverlay) {
                [s overlayDidRequestSeekWord:wi];
            } else {
                [s->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenSpeakFromWord && window.__kittenSpeakFromWord(%ld);", (long)wi] completionHandler:nil];
            }
        });
        if (sentStart != wi) {
            addContextBlockItem(menu, L(@"Ab Satzanfang vorlesen", @"Read from Sentence Start"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                if (fromOverlay) {
                    [s overlayDidRequestSeekWord:sentStart];
                } else {
                    [s->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenSpeakFromWord && window.__kittenSpeakFromWord(%ld);", (long)sentStart] completionHandler:nil];
                }
            });
        }
        addContextBlockItem(menu, L(@"Lesezeichen hier setzen", @"Set Bookmark Here"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            if (fromOverlay) {
                [s overlayDidSetBookmark:wi rangeEnd:wi];
            } else {
                [s->_webView evaluateJavaScript:[NSString stringWithFormat:@"window.__kittenSetBookmark && window.__kittenSetBookmark(%ld);", (long)wi] completionHandler:nil];
            }
        });
        [menu addItem:[NSMenuItem separatorItem]];
        if (sentText.length > 0) {
            addContextBlockItem(menu, L(@"Satz kopieren", @"Copy Sentence"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                copyStringToPasteboard(sentText);
                if (s) s->_lastConsumedPasteboardChangeCount = [NSPasteboard generalPasteboard].changeCount;
            });
        }
        NSString *lookup = cleanLookupTerm(wordText);
        if (lookup.length > 0) {
            NSString *dispLookup = (lookup.length > 24)
                ? [[lookup substringToIndex:23] stringByAppendingString:@"…"]
                : lookup;
            NSString *lbl = [NSString stringWithFormat:L(@"„%@“ nachschlagen", @"Look Up \"%@\""), dispLookup];
            addContextBlockItem(menu, lbl, @"", 0, YES, ^{
                showNativeLookUpInWebView(webView, lookup, pt);
            });
        }
        if (!fromOverlay) {
            [menu addItem:[NSMenuItem separatorItem]];
            addContextBlockItem(menu, L(@"Im Text suchen…", @"Find in Text…"), @"f", cmdMod, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s menuFindInReader:nil];
            });
        }
    } else if ([kind isEqualToString:@"readerEmpty"]) {
        BOOL hasText = [payload[@"hasText"] boolValue];
        if (_speaking) {
            addContextBlockItem(menu, L(@"Pausieren", @"Pause"), togKeyEq, togMods, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s stopSpeakingAtWord:-1];
            });
        } else if (hasText) {
            addContextBlockItem(menu, L(@"Vorlesen", @"Speak"), togKeyEq, togMods, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s menuSpeakFromTab:nil];
            });
        }
        addContextBlockItem(menu, L(@"Zwischenablage vorbereiten", @"Prepare Clipboard"), prepKeyEq, prepMods, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s prepareClipboardForReading:nil];
        });
        [menu addItem:[NSMenuItem separatorItem]];
        addContextBlockItem(menu, L(@"Dokument importieren…", @"Import Document…"), @"o", cmdMod, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s importDocumentFromPanel];
        });
        if (hasText) {
            addContextBlockItem(menu, L(@"Audio exportieren…", @"Export Audio…"), @"e", cmdMod, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s menuExportAudio:nil];
            });
            [menu addItem:[NSMenuItem separatorItem]];
            addContextBlockItem(menu, L(@"Text leeren", @"Clear Text"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s->_webView evaluateJavaScript:@"window.__kittenClearReaderText && window.__kittenClearReaderText();" completionHandler:nil];
            });
        }
    } else if ([kind isEqualToString:@"input"]) {
        BOOL isReadEditor = [payload[@"isReadEditor"] boolValue];
        BOOL hasSel = [payload[@"hasSelection"] boolValue];
        BOOL hasVal = [payload[@"hasValue"] boolValue];
        NSString *selText = [payload[@"selectedText"] isKindOfClass:[NSString class]] ? payload[@"selectedText"] : @"";
        BOOL hasClip = (extractTextFromPasteboard([NSPasteboard generalPasteboard]).length > 0);

        if (isReadEditor && selText.length > 0) {
            addContextBlockItem(menu, L(@"Auswahl vorlesen", @"Read Selection"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s speakText:selText startWord:0 source:@"selection" overrideClone:nil fromOverlay:NO];
            });
            addContextBlockItem(menu, L(@"Auswahl als Audio exportieren…", @"Export Selection as Audio…"), @"", 0, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s exportAudioForText:selText format:[s selectedExportFormat] normalizeLufs:[s exportLufsEnabled]];
            });
            [menu addItem:[NSMenuItem separatorItem]];
        }
        addContextResponderItem(menu, L(@"Widerrufen", @"Undo"), @selector(undo:), @"z", cmdMod, YES);
        [menu addItem:[NSMenuItem separatorItem]];
        addContextResponderItem(menu, L(@"Ausschneiden", @"Cut"), @selector(cut:), @"x", cmdMod, hasSel);
        addContextResponderItem(menu, L(@"Kopieren", @"Copy"), @selector(copy:), @"c", cmdMod, hasSel);
        addContextResponderItem(menu, L(@"Einsetzen", @"Paste"), @selector(paste:), @"v", cmdMod, hasClip);
        if (isReadEditor) {
            addContextBlockItem(menu, L(@"Zwischenablage bereinigt einfügen", @"Paste Cleaned Clipboard"), prepKeyEq, prepMods, hasClip, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s prepareClipboardForReading:nil];
            });
        }
        addContextResponderItem(menu, L(@"Alles auswählen", @"Select All"), @selector(selectAll:), @"a", cmdMod, hasVal);
        NSString *lookup = (selText.length > 0 && selText.length <= 64) ? cleanLookupTerm(selText) : nil;
        if (lookup.length > 0) {
            [menu addItem:[NSMenuItem separatorItem]];
            addContextBlockItem(menu, L(@"Nachschlagen", @"Look Up"), @"", 0, YES, ^{
                showNativeLookUpInWebView(webView, lookup, pt);
            });
        }
    } else if ([kind isEqualToString:@"modelCard"]) {
        NSString *mid = [payload[@"modelId"] isKindOfClass:[NSString class]] ? payload[@"modelId"] : @"";
        NSDictionary *info = [self modelInfoForId:mid];
        if (!info) return;
        NSString *repo = backingRepoIdForModel(mid);
        NSString *localDir = resolvedLocalModelDir(repo);
        BOOL isActive = [[self selectedModelId] isEqualToString:mid];
        BOOL isBundled = ([mid isEqualToString:@"KittenML/kitten-tts-2-nano"] && bundledNanoDir() != nil);
        BOOL isHF = (hfCacheDirForRepo(repo) != nil);
        BOOL isBuiltin = [info[@"builtin"] boolValue];
        BOOL isDownloading = [_downloadingModelId isEqualToString:mid];

        if (!isActive) {
            addContextBlockItem(menu, L(@"Auswählen", @"Select"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s selectModelById:mid];
            });
        }
        if (isHF && !isBundled && !localDir && !isDownloading) {
            addContextBlockItem(menu, L(@"Herunterladen", @"Download"), @"", 0, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s downloadModelById:mid];
            });
        }
        if (localDir.length > 0) {
            addContextBlockItem(menu, L(@"Im Finder anzeigen", @"Reveal in Finder"), @"", 0, YES, ^{
                [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:localDir]]];
            });
        }
        if (repo.length > 0) {
            NSString *copyLbl = isHF ? L(@"Repo-ID kopieren", @"Copy Repo ID") : L(@"Pfad kopieren", @"Copy Path");
            addContextBlockItem(menu, copyLbl, @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                copyStringToPasteboard(repo);
                if (s) s->_lastConsumedPasteboardChangeCount = [NSPasteboard generalPasteboard].changeCount;
            });
        }
        if (isHF && !isBundled && localDir.length > 0) {
            [menu addItem:[NSMenuItem separatorItem]];
            addContextBlockItem(menu, L(@"Aus Cache entfernen…", @"Remove from Cache…"), @"", 0, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s uninstallModelById:mid];
            });
        } else if (!isBuiltin && !isDownloading) {
            [menu addItem:[NSMenuItem separatorItem]];
            addContextBlockItem(menu, L(@"Aus Liste entfernen", @"Remove from List"), @"", 0, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s deleteCustomModelById:mid];
            });
        }
    } else if ([kind isEqualToString:@"cloneCard"]) {
        NSString *cid = [payload[@"cloneId"] isKindOfClass:[NSString class]] ? payload[@"cloneId"] : @"";
        NSDictionary *clone = nil;
        for (NSDictionary *c in [self clonedVoices]) {
            if ([c[@"id"] isEqualToString:cid]) { clone = c; break; }
        }
        if (!clone) return;
        BOOL isActive = [[[NSUserDefaults standardUserDefaults] stringForKey:kActiveCloneIdKey] isEqualToString:cid];
        NSString *audioPath = [clone[@"audioPath"] isKindOfClass:[NSString class]] ? clone[@"audioPath"] : @"";
        BOOL hasAudio = (audioPath.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:audioPath]);

        addContextBlockItem(menu, isActive ? L(@"Deaktivieren", @"Deactivate") : L(@"Verwenden", @"Use"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s toggleCloneById:cid];
        });
        if (hasAudio) {
            addContextBlockItem(menu, L(@"Stimme testen", @"Test Voice"), @"", 0, !_busy, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s testCloneById:cid];
            });
            addContextBlockItem(menu, L(@"Audio-Sample im Finder anzeigen", @"Reveal Audio Sample in Finder"), @"", 0, YES, ^{
                [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:audioPath]]];
            });
        }
        [menu addItem:[NSMenuItem separatorItem]];
        addContextBlockItem(menu, L(@"Löschen…", @"Delete…"), @"", 0, (!_busy && !_speaking), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s deleteCloneById:cid];
        });
    } else if ([kind isEqualToString:@"overlayChrome"]) {
        BOOL isMini = [[self selectedOverlayMode] isEqualToString:@"mini"];
        BOOL isTopRight = [[[NSUserDefaults standardUserDefaults] stringForKey:kOverlayPosKey] isEqualToString:@"topRight"];
        if (_speaking) {
            addContextBlockItem(menu, L(@"Pausieren", @"Pause"), togKeyEq, togMods, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s stopSpeakingAtWord:-1];
            });
        } else {
            addContextBlockItem(menu, L(@"Vorlesen", @"Speak"), togKeyEq, togMods, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s handleGlobalHotKeyId:2];
            });
        }
        addContextBlockItem(menu, L(@"Zwischenablage vorbereiten", @"Prepare Clipboard"), prepKeyEq, prepMods, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s overlayDidRequestPrepareClipboard];
        });
        [menu addItem:[NSMenuItem separatorItem]];
        addContextBlockItem(menu,
                            isMini ? L(@"Classic-Modus (mit Live-Text)", @"Classic Mode (with Live Text)")
                                   : L(@"Mini-Modus (kompakt)", @"Mini Mode (Compact)"),
                            @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            NSString *nextMode = isMini ? @"classic" : @"mini";
            [[NSUserDefaults standardUserDefaults] setObject:nextMode forKey:kOverlayModeKey];
            [s syncOverlayAppearance];
            [s pushState];
        });
        addContextBlockItem(menu,
                            isTopRight ? L(@"Position: Unten", @"Position: Bottom")
                                       : L(@"Position: Oben rechts", @"Position: Top Right"),
                            @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            NSString *nextPos = isTopRight ? @"bottom" : @"topRight";
            [[NSUserDefaults standardUserDefaults] setObject:nextPos forKey:kOverlayPosKey];
            [s->_overlay resetCustomOrigin];
            [s syncOverlayAppearance];
            [s pushState];
        });
        [menu addItem:[NSMenuItem separatorItem]];
        addContextBlockItem(menu, L(@"Hauptfenster öffnen", @"Open Main Window"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s showWindow:nil];
        });
        addContextBlockItem(menu, L(@"Overlay ausblenden", @"Hide Overlay"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) [s overlayDidRequestClose];
        });
    } else if ([kind isEqualToString:@"aboutInfo"]) {
        addContextBlockItem(menu, L(@"System- & Versionsinfo kopieren", @"Copy System & Version Info"), @"", 0, YES, ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;
            copyStringToPasteboard([s buildSystemDiagnosticsText]);
            s->_lastConsumedPasteboardChangeCount = [NSPasteboard generalPasteboard].changeCount;
            if (!s->_speaking && !s->_busy) {
                s->_statusError = NO;
                s->_statusText = L(@"Systeminfo kopiert", @"System info copied");
                [s pushState];
            }
        });
        NSString *hubDir = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/huggingface/hub"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:hubDir]) {
            addContextBlockItem(menu, L(@"HuggingFace-Cache im Finder zeigen", @"Reveal HuggingFace Cache in Finder"), @"", 0, YES, ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) [s openKittenModelsCacheInFinder];
            });
        }
    }

    if (menu.numberOfItems > 0) {
        [menu popUpMenuPositioningItem:nil atLocation:pt inView:webView];
    }
}

- (void)applySpeedChange:(double)speed currentWord:(NSInteger)currentWord fromOverlay:(BOOL)fromOverlay {
    double clamped = MIN(1.6, MAX(0.9, round(speed * 10.0) / 10.0));
    [[NSUserDefaults standardUserDefaults] setDouble:clamped forKey:kSpeedKey];
    _overlaySpeed = clamped;
    if (_overlay.isVisible) {
        [_overlay pushStatePayload:[self overlayPayloadWithChunk:nil]];
    }
    [self pushState];

    if (_speaking && _sessionText.length > 0) {
        BOOL alreadyPending = (_speedRestartTimer != nil);
        [_speedRestartTimer invalidate];
        NSArray<NSString *> *words = [[_sessionText componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                                      filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
        NSInteger maxIdx = MAX(0, (NSInteger)words.count - 1);
        BOOL isPreparing = (_lastLiveChunk && [_lastLiveChunk[@"status"] isEqualToString:@"preparing"]);
        NSInteger nextWord = _speedRestartAnchorWord;
        if (!alreadyPending || nextWord < 0 || nextWord > maxIdx) {
            if (currentWord >= 0) {
                nextWord = isPreparing ? MIN(currentWord, maxIdx) : MIN(currentWord + 1, maxIdx);
            } else {
                nextWord = MIN(MAX(0, _bookmarkWord), maxIdx);
            }
            _speedRestartAnchorWord = nextWord;
        }
        __weak typeof(self) weakSelf = self;
        _speedRestartTimer = [NSTimer scheduledTimerWithTimeInterval:0.26 repeats:NO block:^(NSTimer *t) {
            (void)t;
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || !s->_speaking || s->_sessionText.length == 0) return;
            NSInteger restartAt = (s->_speedRestartAnchorWord >= 0) ? s->_speedRestartAnchorWord : nextWord;
            s->_speedRestartTimer = nil;
            s->_speedRestartAnchorWord = -1;
            [s speakText:s->_sessionText
               startWord:restartAt
                  source:(s->_sessionSource ?: @"tab")
           overrideClone:s->_sessionClone
             fromOverlay:fromOverlay];
        }];
    }
}

- (void)overlayDidChangeSpeed:(double)speed atWord:(NSInteger)currentWord {
    [self applySpeedChange:speed currentWord:currentWord fromOverlay:YES];
}

- (void)previewCurrentVoice {
    if (_previewTask && _previewTask.isRunning) {
        [_previewTask terminate];
        _previewTask = nil;
    }
    NSDictionary *clone = [self activeClonedVoice];
    NSString *selMid = [self selectedModelId];
    if ([selMid isEqualToString:kCustomCloneModelId] && !clone) {
        NSArray *clones = [self clonedVoices];
        if (clones.count > 0) clone = clones[0];
        else {
            _statusText = L(@"Bitte unter „Modelle“ zuerst eine Stimme aufnehmen oder wählen.",
                            @"Save a voice sample under Models first.");
            _statusError = YES;
            [self pushState];
            return;
        }
    }
    if (clone) {
        NSString *ap = clone[@"audioPath"] ?: @"";
        if (ap.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:ap]) {
            _statusText = L(@"Referenz-Audio nicht gefunden.", @"Reference audio not found.");
            _statusError = YES;
            [self pushState];
            return;
        }
    }
    NSString *effectiveModel = clone ? @"KittenML/kitten-tts-2" : backingRepoIdForModel(selMid);
    if ([effectiveModel hasPrefix:@"/"] && !resolvedLocalModelDir(effectiveModel)) {
        _statusText = L(@"Lokaler Modellordner nicht gefunden (verschoben oder gelöscht).",
                        @"Local model folder not found (moved or deleted).");
        _statusError = YES;
        [self pushState];
        return;
    }
    NSString *lang = clampedLanguageCode([self selectedSpeechLang], languagesForModel(effectiveModel));
    NSString *voice = [self selectedVoice];
    NSString *phrase = nil;
    if (clone) {
        NSString *cname = clone[@"name"] ?: @"Custom";
        phrase = [lang isEqualToString:@"de"]
            ? [NSString stringWithFormat:@"Hallo, das ist meine Stimme %@.", cname]
            : [NSString stringWithFormat:@"Hello, this is my voice %@.", cname];
    } else {
        phrase = [lang isEqualToString:@"de"]
            ? [NSString stringWithFormat:@"Hallo, ich bin %@.", voice]
            : [NSString stringWithFormat:@"Hello, this is %@.", voice];
    }

    NSMutableArray<NSString *> *args = [@[
        @"--no-state",
        @"--model", effectiveModel,
        @"--voice", voice,
        @"--lang", lang,
        @"--speed", [NSString stringWithFormat:@"%.2f", [self selectedSpeed]],
        @"--sentence-pause", @"0"
    ] mutableCopy];
    if (clone) {
        [args addObjectsFromArray:@[@"--ref-audio", clone[@"audioPath"]]];
        if ([clone[@"referenceText"] length] > 0) [args addObjectsFromArray:@[@"--ref-text", clone[@"referenceText"]]];
    }
    [args addObjectsFromArray:@[@"--", phrase]];

    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
    task.arguments = args;
    task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    task.standardError = [NSFileHandle fileHandleWithNullDevice];
    _previewTask = task;
    __weak typeof(self) weakSelf = self;
    task.terminationHandler = ^(NSTask *finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s && s->_previewTask == finished) s->_previewTask = nil;
        });
    };
    [task launchAndReturnError:nil];
}

- (void)exportAudioForText:(NSString *)text format:(NSString *)format normalizeLufs:(BOOL)normalizeLufs {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        _statusText = L(@"Bitte zuerst Text zum Exportieren eingeben.", @"Enter text to export first.");
        _statusError = NO;
        [self pushState];
        return;
    }

    NSString *fmt = ([format isEqualToString:@"wav16"] || [format isEqualToString:@"wav24"]) ? format : @"m4a";
    [[NSUserDefaults standardUserDefaults] setObject:fmt forKey:kExportFormatKey];
    [[NSUserDefaults standardUserDefaults] setBool:normalizeLufs forKey:kExportLufsKey];
    BOOL wantM4A = [fmt isEqualToString:@"m4a"];
    NSInteger wavBits = [fmt isEqualToString:@"wav24"] ? 24 : 16;

    NSDictionary *clone = [self activeClonedVoice];
    NSString *selMid = [self selectedModelId];
    if ([selMid isEqualToString:kCustomCloneModelId] && !clone) {
        NSArray *clones = [self clonedVoices];
        if (clones.count > 0) clone = clones[0];
        else {
            _statusText = L(@"Bitte unter „Modelle“ zuerst eine Stimme speichern.",
                            @"Save a voice sample under Models first.");
            _statusError = YES;
            [self pushState];
            return;
        }
    }
    if (clone) {
        NSString *ap = clone[@"audioPath"] ?: @"";
        if (ap.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:ap]) {
            _statusText = [NSString stringWithFormat:L(@"Referenz-Audio für „%@“ nicht gefunden.", @"Reference audio for \"%@\" not found."), clone[@"name"] ?: @""];
            _statusError = YES;
            [self pushState];
            return;
        }
    }
    NSString *effectiveModel = clone ? @"KittenML/kitten-tts-2" : backingRepoIdForModel(selMid);
    if ([effectiveModel hasPrefix:@"/"] && !resolvedLocalModelDir(effectiveModel)) {
        _statusText = L(@"Lokaler Modellordner nicht gefunden (verschoben oder gelöscht).",
                        @"Local model folder not found (moved or deleted).");
        _statusError = YES;
        [self pushState];
        return;
    }

    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.title = L(@"Audio exportieren", @"Export Audio");
    NSString *defaultBase = (_docTitle.length > 0)
        ? [[_docTitle componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:?*\"<>|"]] componentsJoinedByString:@"_"]
        : @"KittenReader";
    if (defaultBase.length > 48) defaultBase = [defaultBase substringToIndex:48];
    panel.nameFieldStringValue = [defaultBase stringByAppendingPathExtension:(wantM4A ? @"m4a" : @"wav")];
    panel.canCreateDirectories = YES;
    if (@available(macOS 11.0, *)) {
        panel.allowedContentTypes = wantM4A ? @[UTTypeMPEG4Audio] : @[UTTypeWAV];
        panel.allowsOtherFileTypes = NO;
    }

    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK || !panel.URL) return;
        NSString *finalPath = panel.URL.path;
        NSString *wantExt = wantM4A ? @"m4a" : @"wav";
        if (![finalPath.pathExtension.lowercaseString isEqualToString:wantExt]) {
            finalPath = [[finalPath stringByDeletingPathExtension] stringByAppendingPathExtension:wantExt];
        }

        NSString *uuid = NSUUID.UUID.UUIDString;
        NSString *wavTarget = wantM4A
            ? [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"kitten_export_%@.wav", uuid]]
            : finalPath;

        NSString *selQual = [self selectedQualityForModel:effectiveModel lang:[self selectedSpeechLang]];
        NSMutableArray<NSString *> *args = [@[
            @"--model", effectiveModel,
            @"--voice", [self selectedVoice],
            @"--lang", [self selectedSpeechLang],
            @"--speed", [NSString stringWithFormat:@"%.2f", [self selectedSpeed]],
            @"--quality", selQual,
            @"--sentence-pause", [NSString stringWithFormat:@"%ld", (long)[self sentencePauseMilliseconds]],
            @"--bits", [NSString stringWithFormat:@"%ld", (long)(wantM4A ? 16 : wavBits)],
            @"--output", wavTarget,
            @"--stdin"
        ] mutableCopy];
        if (normalizeLufs) {
            [args addObjectsFromArray:@[@"--lufs", @"-16.0"]];
        }
        if ([self modelNormalizeEnabled]) {
            [args addObject:@"--normalize-model"];
        }
        if (clone) {
            [args addObjectsFromArray:@[@"--ref-audio", clone[@"audioPath"]]];
            if ([clone[@"referenceText"] length] > 0) [args addObjectsFromArray:@[@"--ref-text", clone[@"referenceText"]]];
        }

        self->_busy = YES;
        self->_statusError = NO;
        self->_statusText = normalizeLufs
            ? L(@"Exportiert Audio (-16 LUFS)…", @"Exporting audio (-16 LUFS)…")
            : L(@"Exportiert Audio…", @"Exporting audio…");
        [self pushState];

        [self runKittenArgs:args stdinText:trimmed completion:^(int code, NSString *err) {
            NSFileManager *fm = [NSFileManager defaultManager];
            if (code != 0) {
                if (![wavTarget isEqualToString:finalPath]) [fm removeItemAtPath:wavTarget error:nil];
                self->_busy = NO;
                self->_statusError = YES;
                self->_statusText = [NSString stringWithFormat:L(@"Export fehlgeschlagen: %@", @"Export failed: %@"), err.length > 0 ? err : @"Error"];
                [self pushState];
                return;
            }
            if (!wantM4A) {
                self->_busy = NO;
                self->_statusError = NO;
                self->_statusText = [NSString stringWithFormat:L(@"Audio gespeichert: %@", @"Audio saved: %@"), [finalPath lastPathComponent]];
                [self pushState];
                return;
            }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSTask *conv = [[NSTask alloc] init];
                conv.executableURL = [NSURL fileURLWithPath:@"/usr/bin/afconvert"];
                conv.arguments = @[@"-f", @"m4af", @"-d", @"aac", @"-q", @"127", wavTarget, finalPath];
                conv.standardOutput = [NSFileHandle fileHandleWithNullDevice];
                conv.standardError = [NSFileHandle fileHandleWithNullDevice];
                BOOL ok = [conv launchAndReturnError:nil];
                if (ok) [conv waitUntilExit];
                ok = (ok && conv.terminationStatus == 0);
                [fm removeItemAtPath:wavTarget error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    self->_busy = NO;
                    self->_statusError = !ok;
                    self->_statusText = ok
                        ? [NSString stringWithFormat:L(@"Audio gespeichert: %@", @"Audio saved: %@"), [finalPath lastPathComponent]]
                        : L(@"Audio-Export fehlgeschlagen.", @"Audio export failed.");
                    [self pushState];
                });
            });
        }];
    }];
}

- (void)overlayDidRequestClose {
    [self cancelOverlayAutoHide];
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    _overlayShownInSession = NO;
    _overlayDismissedByUser = YES;
    _prepared = NO;
    BOOL wasSpeaking = _speaking;
    if (wasSpeaking) {
        _speakGeneration++;
        NSUInteger stopGen = _speakGeneration;
        _speaking = NO;
        _busy = NO;
        [self runControlStopForSession:stopGen completion:nil];
    }
    _paused = NO;
    [_overlay fadeOut];
    if ([self sessionBelongsToTab] && (wasSpeaking || _bookmarkWord >= 0)) {
        _chunkSeq++;
        NSInteger freezeW = wasSpeaking ? -1 : _bookmarkWord;
        [self pushChunkToMain:@{@"status": @"stopped", @"wordStart": @(freezeW), @"rangeEnd": @(_bookmarkRangeEnd), @"seq": @(_chunkSeq)}];
    }
    [self syncReadyStatusIfIdle];
    [self pushState];
}

- (void)resetTabSpeechSession {
    [self cancelOverlayAutoHide];
    if (_speaking) {
        _speakGeneration++;
        NSUInteger stopGen = _speakGeneration;
        _speaking = NO;
        _busy = NO;
        [self runControlStopForSession:stopGen completion:nil];
    }
    _inPreview = NO;
    _previewShowsSample = NO;
    _stayAfterEndActive = NO;
    _overlayShownInSession = NO;
    _bookmarkWord = -1;
    _bookmarkRangeEnd = -1;
    _paused = NO;
    _prepared = NO;
    if ([self sessionBelongsToTab]) _sessionText = nil;
    if (_overlay.isVisible) [_overlay fadeOut];
    [self syncReadyStatusIfIdle];
}

#pragma mark - WKScriptMessageHandler & WKNavigationDelegate

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.request.URL.isFileURL) {
        decisionHandler(WKNavigationActionPolicyAllow);
    } else {
        decisionHandler(WKNavigationActionPolicyCancel);
    }
}

- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *msg = message.body;
    NSString *action = msg[@"action"];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];

    if ([action isEqualToString:@"ready"]) {
        _webReady = YES;
        [self pushState];
        if (_pendingOpenURL) {
            NSURL *openURL = _pendingOpenURL;
            _pendingOpenURL = nil;
            [self handleIncomingPayload:@{@"kind": @"file", @"path": openURL.path} revealOverlay:NO switchToReadTab:YES];
        }
        if (NSProcessInfo.processInfo.environment[@"KITTEN_SNAPSHOT_DIR"].length > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self maybeCaptureSnapshots];
            });
        }
        return;
    }
    if ([action isEqualToString:@"guideState"]) {
        _guideModalOpen = [msg[@"open"] boolValue];
        return;
    }
    if ([action isEqualToString:@"showContextMenu"]) {
        [self showContextMenuWithPayload:msg inWebView:_webView fromOverlay:NO];
        return;
    }
    if ([action isEqualToString:@"dropText"]) {
        NSString *txt = [msg[@"text"] isKindOfClass:[NSString class]] ? msg[@"text"] : @"";
        NSString *htmlStr = [msg[@"html"] isKindOfClass:[NSString class]] ? msg[@"html"] : @"";
        if (txt.length > 0) {
            NSDictionary *payload = (htmlStr.length > 20)
                ? @{@"kind": @"html", @"text": txt, @"html": htmlStr}
                : @{@"kind": @"text", @"text": txt};
            [self handleIncomingPayload:payload revealOverlay:NO switchToReadTab:YES];
        }
        return;
    }
    if ([action isEqualToString:@"importDocument"]) {
        [self importDocumentFromPanel];
        return;
    }
    if ([action isEqualToString:@"selectChapter"]) {
        [self selectDocumentChapterAtIndex:[msg[@"index"] integerValue]];
        return;
    }
    if ([action isEqualToString:@"prepareClipboard"]) {
        [self prepareClipboardForReading:nil];
        return;
    }
    if ([action isEqualToString:@"previewVoice"]) {
        [self previewCurrentVoice];
        return;
    }
    if ([action isEqualToString:@"exportAudio"]) {
        NSString *fmt = [msg[@"format"] isKindOfClass:[NSString class]] ? msg[@"format"] : [self selectedExportFormat];
        BOOL lufs = (msg[@"lufs"] != nil) ? [msg[@"lufs"] boolValue] : [self exportLufsEnabled];
        [self exportAudioForText:(msg[@"text"] ?: @"") format:fmt normalizeLufs:lufs];
        return;
    }
    if ([action isEqualToString:@"refreshModels"]) {
        if (!_engineStatus && !_engineProbing) [self probeEngineStatus:nil];
        [self pushState];
        return;
    }
    if ([action isEqualToString:@"speak"]) {
        NSInteger sw = [msg[@"startWord"] integerValue];
        NSString *src = [msg[@"source"] isKindOfClass:[NSString class]] ? msg[@"source"] : @"tab";
        [self speakText:msg[@"text"] ?: @"" startWord:sw source:src overrideClone:nil];
        return;
    }
    if ([action isEqualToString:@"speakClipboard"]) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        _lastConsumedPasteboardChangeCount = pb.changeCount;
        NSDictionary *payload = extractPayloadFromPasteboard(pb);
        NSString *pkind = payload[@"kind"] ?: @"";
        if ([pkind isEqualToString:@"url"] || [pkind isEqualToString:@"file"] || [pkind isEqualToString:@"html"]) {
            [self handleIncomingPayload:payload revealOverlay:NO switchToReadTab:YES autoSpeak:YES];
            return;
        }
        NSString *clip = payload[@"text"] ?: @"";
        BOOL fromTab = [msg[@"fromTab"] boolValue];
        [self speakText:clip startWord:0 source:(fromTab ? @"clipboardTab" : @"clipboard") overrideClone:nil];
        return;
    }
    if ([action isEqualToString:@"stop"]) {
        NSInteger wi = msg[@"wordIndex"] ? [msg[@"wordIndex"] integerValue] : -1;
        [self stopSpeakingAtWord:wi rangeEnd:wi];
        return;
    }
    if ([action isEqualToString:@"setBookmark"]) {
        NSInteger wi = MAX(0, [msg[@"wordIndex"] integerValue]);
        NSInteger re = msg[@"rangeEnd"] ? MAX(wi, [msg[@"rangeEnd"] integerValue]) : wi;
        if (_speaking) {
            [self stopSpeakingAtWord:wi rangeEnd:re];
            return;
        }
        _bookmarkWord = wi;
        _bookmarkRangeEnd = re;
        [self saveReadingPositionForCurrentDoc];
        if (_sessionText.length > 0 && [self sessionBelongsToTab]) {
            _paused = YES;
        }
        if (_overlay.isVisible && [self sessionBelongsToTab] && !_inPreview) {
            [_overlay pushStatePayload:[self overlayPayloadWithChunk:nil]];
        }
        return;
    }
    if ([action isEqualToString:@"clearBookmark"]) {
        [self clearCurrentDocumentContext];
        [self resetTabSpeechSession];
        [self pushState];
        return;
    }
    if ([action isEqualToString:@"pasteClipboardIntoTab"]) {
        [self prepareClipboardForReading:nil];
        return;
    }
    if ([action isEqualToString:@"previewOverlay"]) { [self previewOverlay:nil]; return; }
    if ([action isEqualToString:@"openKeyboardSettings"]) {
        [self openSystemKeyboardShortcuts];
        return;
    }
    if ([action isEqualToString:@"requestAccessibility"]) {
        [self openAccessibilitySettingsWithPrompt:YES];
        return;
    }
    if ([action isEqualToString:@"checkAccessibility"]) {
        BOOL trusted = AXIsProcessTrusted();
        if (trusted != _lastAccessibilityGranted || [msg[@"force"] boolValue]) {
            _lastAccessibilityGranted = trusted;
            [self pushState];
        }
        return;
    }
    if ([action isEqualToString:@"setShortcutRecording"]) {
        if ([msg[@"active"] boolValue]) [self uninstallGlobalHotKeys];
        else [self installGlobalHotKeys];
        return;
    }
    if ([action isEqualToString:@"saveCustomShortcuts"]) {
        UInt32 tCode = msg[@"toggleCode"] ? (UInt32)[msg[@"toggleCode"] integerValue] : [self toggleHotKeyCode];
        UInt32 tMods = [msg[@"toggleMods"] isKindOfClass:[NSDictionary class]] ? carbonModsFromDict(msg[@"toggleMods"]) : [self toggleHotKeyMods];
        UInt32 pCode = msg[@"prepareCode"] ? (UInt32)[msg[@"prepareCode"] integerValue] : [self prepareHotKeyCode];
        UInt32 pMods = [msg[@"prepareMods"] isKindOfClass:[NSDictionary class]] ? carbonModsFromDict(msg[@"prepareMods"]) : [self prepareHotKeyMods];
        BOOL closeModal = (msg[@"close"] == nil) ? YES : [msg[@"close"] boolValue];
        [self saveGlobalHotKeysToggleCode:tCode toggleMods:tMods prepareCode:pCode prepareMods:pMods closeModal:closeModal];
        return;
    }
    if ([action isEqualToString:@"resetCustomShortcuts"]) {
        [self saveGlobalHotKeysToggleCode:kDefaultToggleHotKeyCode
                               toggleMods:kDefaultToggleHotKeyMods
                              prepareCode:kDefaultPrepareHotKeyCode
                              prepareMods:kDefaultPrepareHotKeyMods
                               closeModal:NO];
        return;
    }
    if ([action isEqualToString:@"checkUpdates"]) { [self checkForUpdatesManual:[msg[@"manual"] boolValue]]; return; }
    if ([action isEqualToString:@"installUpdate"]) { [self installUpdateCleanly]; return; }
    if ([action isEqualToString:@"refreshEngineStatus"]) {
        if (!_engineProbing) [self probeEngineStatus:nil];
        return;
    }
    if ([action isEqualToString:@"freeMemoryNow"]) {
        if (_speaking || _busy) return;
        _busy = YES;
        _statusText = L(@"Gibt Modell-Speicher frei…", @"Freeing model memory…");
        [self pushState];
        [self runKittenArgs:@[@"--unload", @"--model", @""] stdinText:nil completion:^(int code, NSString *err) {
            (void)code; (void)err;
            self->_busy = NO;
            self->_statusError = NO;
            self->_statusText = L(@"Speicher freigegeben · Worker ruht (0 MB)", @"Memory freed · Worker idle (0 MB)");
            [self probeEngineStatus:nil];
        }];
        return;
    }

    if ([action isEqualToString:@"setPref"]) {
        NSString *key = msg[@"key"];
        id val = msg[@"value"];
        if ([key isEqualToString:@"theme"]) {
            [d setObject:val forKey:kThemeKey];
            [self syncOverlayAppearance];
            if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
        }
        else if ([key isEqualToString:@"appearance"]) {
            [d setObject:val forKey:kAppearanceKey];
            [self applyAppearance];
            if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
        }
        else if ([key isEqualToString:@"hideHairlines"]) {
            [d setBool:[val boolValue] forKey:kHideHairlinesKey];
            [self syncOverlayAppearance];
            if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
        }
        else if ([key isEqualToString:@"uiLang"]) {
            [d setObject:val forKey:kUILangKey];
            [self buildMainMenu];
            [self buildStatusItem];
            [self syncOverlayAppearance];
            if (_inPreview && _previewShowsSample && _overlay.isVisible) {
                [self previewOverlay:nil];
            } else if (_inPreview && _overlay.isVisible) {
                [self scheduleOverlayAutoHide:6.0];
            }
            if (!_busy && !_speaking && !_statusError) {
                [self syncReadyStatusIfIdle];
            }
            NSTimeInterval lastTs = [d doubleForKey:kLastUpdateTsKey];
            if (lastTs > 0) _updateState[@"lastChecked"] = [self formattedTimestamp:lastTs];
            if ([_updateState[@"updateAvailable"] boolValue]) {
                _updateState[@"message"] = [NSString stringWithFormat:L(@"kittenml %@ ist verfügbar. Klicke zum sauberen Installieren.", @"kittenml %@ is available. Click to install cleanly."), _updateState[@"latestVersion"]];
            } else if ([_updateState[@"message"] length] > 0) {
                _updateState[@"message"] = L(@"Alle Komponenten sind aktuell.", @"All components are up to date.");
            }
        }
        else if ([key isEqualToString:@"speechLang"]) { [d setObject:val forKey:kSpeechLangKey]; }
        else if ([key isEqualToString:@"speed"]) {
            NSInteger cw = msg[@"currentWord"] ? [msg[@"currentWord"] integerValue] : -1;
            [self applySpeedChange:[val doubleValue] currentWord:cw fromOverlay:NO];
            return;
        }
        else if ([key isEqualToString:@"sentencePause"]) {
            NSString *sp = ([val isEqualToString:@"tight"] || [val isEqualToString:@"relaxed"]) ? val : @"natural";
            [d setObject:sp forKey:kSentencePauseKey];
        }
        else if ([key isEqualToString:@"modelNormalize"]) {
            [d setBool:[val boolValue] forKey:kModelNormalizeKey];
        }
        else if ([key isEqualToString:@"modelQuality"] && [val isKindOfClass:[NSString class]]) {
            NSString *curMid = [self selectedModelId];
            NSString *curLang = [self selectedSpeechLang];
            NSDictionary *profile = qualityProfileForModel(curMid, curLang);
            BOOL allowed = NO;
            for (NSDictionary *o in (profile[@"options"] ?: @[])) {
                if ([o[@"id"] isEqualToString:val]) { allowed = YES; break; }
            }
            if (allowed) {
                NSString *repo = backingRepoIdForModel(curMid);
                NSMutableDictionary *map = [([d dictionaryForKey:kModelQualityMapKey] ?: @{}) mutableCopy];
                map[repo] = val;
                [d setObject:map forKey:kModelQualityMapKey];
            }
        }
        else if ([key isEqualToString:@"idleTtlMode"]) {
            NSString *im = ([val isEqualToString:@"60"] || [val isEqualToString:@"300"]) ? val : @"auto";
            [d setObject:im forKey:kIdleTtlKey];
            [self applyIdleTtlToDaemon:nil];
        }
        else if ([key isEqualToString:@"readerFontSize"]) {
            NSString *fs = ([val isEqualToString:@"sm"] || [val isEqualToString:@"lg"] || [val isEqualToString:@"xl"]) ? val : @"md";
            [d setObject:fs forKey:kReaderFontSizeKey];
            [self syncOverlayAppearance];
        }
        else if ([key isEqualToString:@"exportFormat"]) {
            NSString *ef = ([val isEqualToString:@"wav16"] || [val isEqualToString:@"wav24"]) ? val : @"m4a";
            [d setObject:ef forKey:kExportFormatKey];
        }
        else if ([key isEqualToString:@"exportLufs"]) {
            [d setBool:[val boolValue] forKey:kExportLufsKey];
        }
        else if ([key isEqualToString:@"overlayVisibility"]) {
            [d setObject:val forKey:kOverlayVisKey];
            [d setBool:![val isEqualToString:@"off"] forKey:kOverlayOnKey];
            BOOL wasPreview = _inPreview;
            _inPreview = NO;
            _previewShowsSample = NO;
            [self cancelOverlayAutoHide];
            if ([val isEqualToString:@"off"]) {
                _stayAfterEndActive = NO;
                _overlayShownInSession = NO;
                [_overlay fadeOut];
            } else if (wasPreview && [self shouldShowOverlayNow] && (_speaking || _paused || _stayAfterEndActive)) {
                _overlayShownInSession = YES;
                NSDictionary *syncChunk = _speaking ? [self currentSyncedChunkForOverlay] : nil;
                [_overlay pushStatePayload:[self overlayPayloadWithChunk:syncChunk]];
            } else {
                [self updateOverlayVisibilityForWindowState];
            }
        }
        else if ([key isEqualToString:@"overlayMode"]) {
            [d setObject:val forKey:kOverlayModeKey];
            [self syncOverlayAppearance];
            if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
        }
        else if ([key isEqualToString:@"overlayPos"]) {
            [d setObject:val forKey:kOverlayPosKey];
            [_overlay resetCustomOrigin];
            [self syncOverlayAppearance];
            if (_inPreview && _overlay.isVisible) [self scheduleOverlayAutoHide:6.0];
        }
        else if ([key isEqualToString:@"overlayAfterEnd"]) {
            [d setObject:val forKey:kOverlayEndKey];
            BOOL wasPreview = _inPreview;
            _inPreview = NO;
            _previewShowsSample = NO;
            [self cancelOverlayAutoHide];
            if ([val isEqualToString:@"fade"]) {
                _stayAfterEndActive = NO;
            }
            if (wasPreview && [self shouldShowOverlayNow] && (_speaking || _paused || _stayAfterEndActive)) {
                _overlayShownInSession = YES;
                NSDictionary *syncChunk = _speaking ? [self currentSyncedChunkForOverlay] : nil;
                [_overlay pushStatePayload:[self overlayPayloadWithChunk:syncChunk]];
            } else {
                [self updateOverlayVisibilityForWindowState];
            }
        }
        else if ([key isEqualToString:@"autoUpdateCheck"]) { [d setBool:[val boolValue] forKey:kAutoUpdateKey]; }
        [self pushState];
        return;
    }

    if ([action isEqualToString:@"selectModel"]) {
        [self selectModelById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"selectVoice"]) {
        NSString *v = msg[@"voice"];
        if (v.length > 0) {
            [d removeObjectForKey:kActiveCloneIdKey];
            if ([[self selectedModelId] isEqualToString:kCustomCloneModelId]) [d setObject:@"KittenML/kitten-tts-2" forKey:kModelIdKey];
            [d setObject:v forKey:kVoiceKey];
            [self syncReadyStatusIfIdle];
            [self pushState];
        }
        return;
    }
    if ([action isEqualToString:@"selectClone"]) {
        NSString *cid = msg[@"id"];
        if (cid.length > 0) {
            [d setObject:cid forKey:kActiveCloneIdKey];
            [d setObject:kCustomCloneModelId forKey:kModelIdKey];
            [self syncReadyStatusIfIdle];
            [self pushState];
        }
        return;
    }
    if ([action isEqualToString:@"installAppUpdate"]) {
        [self downloadAppUpdateWithVerification];
        return;
    }
    if ([action isEqualToString:@"openModelsCache"]) {
        [self openKittenModelsCacheInFinder];
        return;
    }
    if ([action isEqualToString:@"resetSettings"]) {
        [self resetSettingsToDefaults];
        return;
    }
    if ([action isEqualToString:@"cancelDownload"]) {
        if (!_downloadingModelId) return;
        NSString *mid = _downloadingModelId;
        NSString *repo = backingRepoIdForModel(mid);
        NSArray<NSDictionary *> *modelsSnapshot = [self allModels];
        _downloadGen++;
        NSUInteger cancelGen = _downloadGen;
        _downloadCancelled = YES;
        NSTask *task = _downloadTask;
        _downloadTask = nil;
        pid_t tpid = (task && task.isRunning) ? task.processIdentifier : 0;
        if (task && task.isRunning) {
            [task terminate];
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            if (task) {
                for (int i = 0; i < 30 && task.isRunning; i++) usleep(50000);
                if (task.isRunning && tpid > 0) kill(tpid, SIGKILL);
                [task waitUntilExit];
            }
            BOOL wasKitten2 = isKitten2Repo(repo);
            NSString *cacheDir = hfCacheDirForRepo(repo);
            if (cacheDir && !isModelCachedLocally(mid)) {
                removeHFCacheRepoSafely(cacheDir, nil);
                if (wasKitten2) removeChatterboxCacheIfUnused(modelsSnapshot, repo);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_downloadGen != cancelGen) return;
                self->_downloadCancelled = NO;
                self->_busy = NO;
                self->_downloadingModelId = nil;
                self->_downloadProgress = nil;
                self->_statusError = NO;
                self->_statusText = L(@"Download abgebrochen", @"Download cancelled");
                [self pushState];
            });
        });
        return;
    }
    if ([action isEqualToString:@"downloadModel"]) {
        [self downloadModelById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"uninstallModel"]) {
        [self uninstallModelById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"deleteCustomModel"]) {
        [self deleteCustomModelById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"importLocalFolder"]) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseDirectories = YES; panel.canChooseFiles = NO;
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        NSString *path = panel.URL.path;
        NSString *mtype = @"";
        if (isSupertonicDir(path)) {
            mtype = @"SUPERTONIC";
        } else {
            NSString *cfgPath = [path stringByAppendingPathComponent:@"config.json"];
            NSData *cfgData = [NSData dataWithContentsOfFile:cfgPath];
            if (!cfgData) {
                [self pushFeedback:@"import-feedback"
                              text:L(@"Weder KittenTTS config.json noch Supertonic onnx/vocoder.onnx im gewählten Ordner gefunden.",
                                     @"Neither KittenTTS config.json nor Supertonic onnx/vocoder.onnx found in selected folder.")
                           isError:YES];
                return;
            }
            id cfgObj = [NSJSONSerialization JSONObjectWithData:cfgData options:0 error:nil];
            mtype = [cfgObj isKindOfClass:[NSDictionary class]] ? ([cfgObj[@"type"] isKindOfClass:[NSString class]] ? cfgObj[@"type"] : @"") : @"";
            NSSet *supported = [NSSet setWithObjects:@"KITTEN2_TINY", @"KITTEN2", @"ONNX1", @"ONNX2", nil];
            if (![supported containsObject:mtype]) {
                [self pushFeedback:@"import-feedback"
                              text:L(@"Nicht unterstütztes Modellformat (erwartet KittenTTS config.json oder Supertonic 3 onnx/).",
                                     @"Unsupported model format (expects KittenTTS config.json or Supertonic 3 onnx/).")
                           isError:YES];
                return;
            }
        }
        NSString *name = path.lastPathComponent;
        BOOL exists = NO;
        for (NSDictionary *m in [self allModels]) {
            if ([m[@"id"] isEqualToString:path]) { exists = YES; break; }
        }
        if (!exists) {
            NSMutableArray *custom = [[self customModels] mutableCopy];
            [custom addObject:@{@"id": path, @"name": name, @"short": [name substringToIndex:MIN(name.length, (NSUInteger)14)],
                                @"subDE": [NSString stringWithFormat:@"Importiert (%@) · %@", mtype, path],
                                @"subEN": [NSString stringWithFormat:@"Imported (%@) · %@", mtype, path], @"builtin": @NO}];
            [d setObject:custom forKey:kCustomModelsKey];
        }
        [d setObject:path forKey:kModelIdKey];
        [d removeObjectForKey:kActiveCloneIdKey];
        [self syncReadyStatusIfIdle];
        [self pushFeedback:@"import-feedback"
                      text:[NSString stringWithFormat:(exists ? L(@"Modell bereits vorhanden, aktiviert: %@", @"Model already exists, selected: %@")
                                                              : L(@"Modell importiert: %@", @"Imported: %@")), name]
                   isError:NO];
        [self pushState];
        return;
    }
    if ([action isEqualToString:@"addHFModel"]) {
        NSString *repo = [msg[@"repo"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        while ([repo hasSuffix:@"/"]) repo = [repo substringToIndex:repo.length - 1];
        BOOL hasWS = ([repo rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound);
        if (hasWS || hfCacheDirForRepo(repo) == nil) {
            [self pushFeedback:@"import-feedback"
                          text:L(@"Ungültige HuggingFace Repo-ID (Format: owner/repo).", @"Invalid HuggingFace repo ID (format: owner/repo).")
                       isError:YES];
            return;
        }
        BOOL exists = NO;
        for (NSDictionary *m in [self allModels]) {
            if ([m[@"id"] isEqualToString:repo]) { exists = YES; break; }
        }
        if (!exists) {
            NSString *sn = repo.lastPathComponent;
            NSMutableArray *custom = [[self customModels] mutableCopy];
            [custom addObject:@{@"id": repo, @"name": sn, @"short": [sn substringToIndex:MIN(sn.length, (NSUInteger)14)],
                                @"subDE": [NSString stringWithFormat:@"HuggingFace Import · %@", repo],
                                @"subEN": [NSString stringWithFormat:@"HuggingFace import · %@", repo], @"builtin": @NO}];
            [d setObject:custom forKey:kCustomModelsKey];
        }
        [d setObject:repo forKey:kModelIdKey];
        [d removeObjectForKey:kActiveCloneIdKey];
        [self syncReadyStatusIfIdle];
        [self clearInputs:@[@"input-hf-repo"]];
        [self pushFeedback:@"import-feedback"
                      text:[NSString stringWithFormat:(exists ? L(@"Modell bereits vorhanden, aktiviert: %@", @"Model already exists, selected: %@")
                                                              : L(@"Modell hinzugefügt: %@", @"Model added: %@")), repo]
                   isError:NO];
        [self pushState];
        return;
    }
    if ([action isEqualToString:@"toggleMicRecording"]) {
        if (_isRecording) [self stopMicRecording];
        else [self startMicRecording];
        return;
    }
    if ([action isEqualToString:@"openMicSettings"]) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"]];
        return;
    }
    if ([action isEqualToString:@"togglePreviewPendingAudio"]) {
        [self togglePreviewPendingAudio];
        return;
    }
    if ([action isEqualToString:@"discardPendingAudio"]) {
        [self discardPendingAudio];
        return;
    }
    if ([action isEqualToString:@"pickCloneAudio"]) {
        if (_isRecording) [self stopMicRecording];
        [self stopPendingSamplePlayback];
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = YES; panel.canChooseDirectories = NO;
        panel.allowedContentTypes = @[UTTypeAudio, UTTypeWAV, UTTypeMP3, UTTypeMPEG4Audio];
        if ([panel runModal] == NSModalResponseOK && panel.URL) {
            [self cleanupUnsavedRecordingFile];
            _pendingAudioPath = panel.URL.path;
            _pendingAudioIsRecorded = NO;
            NSDictionary *q = analyzeVoiceSampleQuality(_pendingAudioPath);
            _pendingAudioDuration = [q[@"durationSec"] doubleValue];
            _pendingAudioQuality = q;
            _micDenied = NO;
            NSString *st = q[@"state"] ?: @"ok";
            NSString *msgText = isEnglishUI() ? (q[@"reasonEN"] ?: @"") : (q[@"reasonDE"] ?: @"");
            NSString *lvl = [st isEqualToString:@"invalid"] ? @"error" : ([st isEqualToString:@"warn"] ? @"warn" : @"");
            [self pushFeedback:@"clone-feedback" text:msgText level:lvl];
            [self pushState];
        }
        return;
    }
    if ([action isEqualToString:@"saveClone"]) {
        if (_isRecording) {
            [self pushFeedback:@"clone-feedback" text:L(@"Bitte zuerst die laufende Aufnahme stoppen.", @"Stop the current recording first.") isError:YES];
            return;
        }
        [self stopPendingSamplePlayback];
        NSString *name = [msg[@"name"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (name.length == 0 || _pendingAudioPath.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:_pendingAudioPath]) {
            [self pushFeedback:@"clone-feedback" text:L(@"Bitte Namen und gültiges Audio-Sample angeben.", @"Provide a name and valid audio sample.") isError:YES];
            return;
        }
        if ([_pendingAudioQuality[@"state"] isEqualToString:@"invalid"]) {
            NSString *reason = isEnglishUI() ? (_pendingAudioQuality[@"reasonEN"] ?: @"Invalid audio sample.") : (_pendingAudioQuality[@"reasonDE"] ?: @"Ungültiges Audio-Sample.");
            [self pushFeedback:@"clone-feedback" text:reason isError:YES];
            return;
        }
        NSString *cid = [[NSUUID UUID] UUIDString];
        NSMutableArray *clones = [[self clonedVoices] mutableCopy];
        [clones addObject:@{@"id": cid, @"name": name, @"audioPath": _pendingAudioPath, @"referenceText": msg[@"transcript"] ?: @""}];
        [d setObject:clones forKey:kClonedVoicesKey];
        [d setObject:cid forKey:kActiveCloneIdKey];
        [d setObject:kCustomCloneModelId forKey:kModelIdKey];
        _pendingAudioPath = nil;
        _pendingAudioIsRecorded = NO;
        _pendingAudioDuration = 0.0;
        _pendingAudioQuality = nil;
        [self syncReadyStatusIfIdle];
        [self clearInputs:@[@"input-clone-name", @"input-clone-transcript"]];
        [self pushFeedback:@"clone-feedback" text:[NSString stringWithFormat:L(@"Stimme „%@“ gespeichert und aktiviert.", @"Voice \"%@\" saved and activated."), name] isError:NO];
        [self pushState];
        return;
    }
    if ([action isEqualToString:@"testClone"]) {
        [self testCloneById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"toggleClone"]) {
        [self toggleCloneById:msg[@"id"]];
        return;
    }
    if ([action isEqualToString:@"deleteClone"]) {
        [self deleteCloneById:msg[@"id"]];
        return;
    }
}

#pragma mark - Automated Native Retina Snapshot Helper (only when KITTEN_SNAPSHOT_DIR env var is set)

- (void)maybeCaptureSnapshots {
    NSString *outDir = NSProcessInfo.processInfo.environment[@"KITTEN_SNAPSHOT_DIR"];
    if (outDir.length == 0) return;

    NSString *sampleText = @"Gute Texte verdienen ein ruhiges, angenehmes Lesetempo. Ob beim Anhören eines Artikels, beim Prüfen eigener Entwürfe oder bei längeren Dokumenten: Das Vorlesen entlastet die Augen, während jedes einzelne Wort mühelos mitverfolgt werden kann.";
    NSString *sampleTextEN = @"Good writing deserves to be heard at a calm, unhurried pace. Whether you are catching up on an article, reviewing your own draft, or reading through a longer document, listening lets your eyes rest while every word stays easy to follow.";
    NSString *overlayTextDE = @"Gute Texte verdienen ein ruhiges, angenehmes Lesetempo, bei dem jedes Wort mühelos mitverfolgt werden kann.";
    NSString *overlayTextEN = @"Good writing deserves a calm, unhurried pace where every single word stays easy to follow.";
    NSArray<NSDictionary *> *mainShots = @[
        @{@"file": @"b5_tab_read_smoky_dark.png", @"js": [NSString stringWithFormat:@"window.__kittenSetReadText('%@'); window.__kittenSnap({tab:'read', theme:'smokyFire', mode:'dark', uiLang:'de', chunk:{status:'snapshot', wordStart:0, wordEnd:15, highlightWord:6, seq:1}});", [sampleText stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"]]},
        @{@"file": @"b5_tab_read_en_smoky_dark.png", @"js": [NSString stringWithFormat:@"window.__kittenSetReadText('%@'); window.__kittenSnap({tab:'read', theme:'smokyFire', mode:'dark', uiLang:'en', chunk:{status:'snapshot', wordStart:0, wordEnd:15, highlightWord:6, seq:2}});", [sampleTextEN stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"]]},
        @{@"file": @"b5_tab_read_pine_dark.png", @"js": [NSString stringWithFormat:@"window.__kittenSetReadText('%@'); window.__kittenSnap({tab:'read', theme:'pineEmber', mode:'dark', uiLang:'en', chunk:{status:'snapshot', wordStart:0, wordEnd:15, highlightWord:6, seq:3}});", [sampleTextEN stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"]]},
        @{@"file": @"b5_tab_read_plum_dark.png", @"js": [NSString stringWithFormat:@"window.__kittenSetReadText('%@'); window.__kittenSnap({tab:'read', theme:'obsidianPlum', mode:'dark', uiLang:'en', chunk:{status:'snapshot', wordStart:0, wordEnd:15, highlightWord:6, seq:4}});", [sampleTextEN stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"]]},
    ];
    NSArray<NSDictionary *> *overlayShots = @[
        @{
            @"file": @"b5_overlay_classic_smoky_dark.png",
            @"payload": @{@"uiLang":@"de", @"theme":@"smokyFire", @"mode":@"dark", @"layout":@"classic", @"hideHairlines":@NO, @"reduceTransparency":@YES, @"voice":@"Paul", @"model":@"Nano", @"speed":@1.1, @"speaking":@YES, @"paused":@NO, @"prepared":@NO, @"text":overlayTextDE, @"bookmarkWord":@0, @"chunk":@{@"status":@"snapshot", @"wordStart":@0, @"wordEnd":@12, @"highlightWord":@5, @"seq":@1}}
        },
        @{
            @"file": @"b5_overlay_classic_en_smoky_dark.png",
            @"payload": @{@"uiLang":@"en", @"theme":@"smokyFire", @"mode":@"dark", @"layout":@"classic", @"hideHairlines":@NO, @"reduceTransparency":@YES, @"voice":@"Eleanor", @"model":@"Nano", @"speed":@1.1, @"speaking":@YES, @"paused":@NO, @"prepared":@NO, @"text":overlayTextEN, @"bookmarkWord":@0, @"chunk":@{@"status":@"snapshot", @"wordStart":@0, @"wordEnd":@12, @"highlightWord":@5, @"seq":@1}}
        },
        @{
            @"file": @"b5_overlay_classic_pine_dark.png",
            @"payload": @{@"uiLang":@"en", @"theme":@"pineEmber", @"mode":@"dark", @"layout":@"classic", @"hideHairlines":@NO, @"reduceTransparency":@YES, @"voice":@"Eleanor", @"model":@"Nano", @"speed":@1.1, @"speaking":@YES, @"paused":@NO, @"prepared":@NO, @"text":overlayTextEN, @"bookmarkWord":@0, @"chunk":@{@"status":@"snapshot", @"wordStart":@0, @"wordEnd":@12, @"highlightWord":@5, @"seq":@1}}
        },
        @{
            @"file": @"b5_overlay_classic_plum_dark.png",
            @"payload": @{@"uiLang":@"en", @"theme":@"obsidianPlum", @"mode":@"dark", @"layout":@"classic", @"hideHairlines":@NO, @"reduceTransparency":@YES, @"voice":@"Eleanor", @"model":@"Nano", @"speed":@1.1, @"speaking":@YES, @"paused":@NO, @"prepared":@NO, @"text":overlayTextEN, @"bookmarkWord":@0, @"chunk":@{@"status":@"snapshot", @"wordStart":@0, @"wordEnd":@12, @"highlightWord":@5, @"seq":@1}}
        },
    ];

    [self captureMainShotIndex:0 list:mainShots overlayList:overlayShots outDir:outDir];
}

- (void)captureMainShotIndex:(NSUInteger)idx list:(NSArray<NSDictionary *> *)shots overlayList:(NSArray<NSDictionary *> *)overlayShots outDir:(NSString *)outDir {
    if (idx >= shots.count) {
        [self captureOverlayShotIndex:0 list:overlayShots outDir:outDir];
        return;
    }
    NSDictionary *s = shots[idx];
    NSArray<NSNumber *> *sz = s[@"size"];
    NSRect f = _window.frame;
    f.size = (sz.count == 2) ? NSMakeSize([sz[0] doubleValue], [sz[1] doubleValue]) : NSMakeSize(780, 620);
    [_window setFrame:f display:YES animate:NO];
    NSString *script = [NSString stringWithFormat:
        @"%@; void document.body.offsetHeight;"
         "document.getAnimations().forEach(a => { try { a.finish(); } catch (_) {} });"
         "void document.body.offsetHeight;",
        s[@"js"]];
    [_webView evaluateJavaScript:script completionHandler:^(id res, NSError *err) {
        if (err) NSLog(@"Snapshot JS error (%@): %@", s[@"file"], err);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
            [self->_webView takeSnapshotWithConfiguration:cfg completionHandler:^(NSImage *img, NSError *sErr) {
                if (img) {
                    NSData *tiff = img.TIFFRepresentation;
                    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:tiff];
                    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                    [png writeToFile:[outDir stringByAppendingPathComponent:s[@"file"]] atomically:YES];
                }
                [self captureMainShotIndex:(idx + 1) list:shots overlayList:overlayShots outDir:outDir];
            }];
        });
    }];
}

- (void)captureOverlayShotIndex:(NSUInteger)idx list:(NSArray<NSDictionary *> *)shots outDir:(NSString *)outDir {
    if (idx >= shots.count) {
        [NSApp terminate:nil];
        return;
    }
    NSDictionary *s = shots[idx];
    NSString *path = [outDir stringByAppendingPathComponent:s[@"file"]];
    [_overlay captureSnapshotToFile:path payload:s[@"payload"] completion:^{
        [self captureOverlayShotIndex:(idx + 1) list:shots outDir:outDir];
    }];
}

#pragma mark - Menus & Lifecycle

- (void)buildMainMenu {
    NSMenu *mainMenu = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"KittenReader"];
    [appMenu addItemWithTitle:L(@"Über KittenReader", @"About KittenReader") action:@selector(openAboutTab:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:L(@"Einstellungen…", @"Settings…") action:@selector(openSettingsTab:) keyEquivalent:@","];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:L(@"Fenster ausblenden", @"Hide Window") action:@selector(hideWindow:) keyEquivalent:@"h"];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:L(@"KittenReader beenden", @"Quit KittenReader") action:@selector(quitApp:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    [mainMenu addItem:appItem];

    NSMenuItem *fileItem = [[NSMenuItem alloc] init];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:L(@"Ablage", @"File")];
    [fileMenu addItemWithTitle:L(@"Dokument importieren…", @"Import Document…") action:@selector(menuImportDocument:) keyEquivalent:@"o"];
    [fileMenu addItemWithTitle:L(@"Audio exportieren…", @"Export Audio…") action:@selector(menuExportAudio:) keyEquivalent:@"e"];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *speakMenuItem = [[NSMenuItem alloc] initWithTitle:L(@"Vorlesen / Pausieren", @"Speak / Pause")
                                                           action:@selector(menuSpeakFromTab:)
                                                    keyEquivalent:@"\r"];
    speakMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    [fileMenu addItem:speakMenuItem];
    NSMenuItem *stopMenuItem = [[NSMenuItem alloc] initWithTitle:L(@"Vorlesen stoppen", @"Stop Speaking")
                                                          action:@selector(stopSpeaking:)
                                                   keyEquivalent:@"."];
    stopMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    [fileMenu addItem:stopMenuItem];
    fileItem.submenu = fileMenu;
    [mainMenu addItem:fileItem];

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:L(@"Bearbeiten", @"Edit")];
    [editMenu addItemWithTitle:L(@"Widerrufen", @"Undo") action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:L(@"Ausschneiden", @"Cut") action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:L(@"Kopieren", @"Copy") action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:L(@"Einsetzen", @"Paste") action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:L(@"Im Text suchen…", @"Find in Text…") action:@selector(menuFindInReader:) keyEquivalent:@"f"];
    [editMenu addItemWithTitle:L(@"Alles auswählen", @"Select All") action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;
    [mainMenu addItem:editItem];

    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:L(@"Ansicht", @"View")];
    [viewMenu addItemWithTitle:L(@"Vorlesen", @"Read") action:@selector(openReadTab:) keyEquivalent:@"1"];
    [viewMenu addItemWithTitle:L(@"Modelle", @"Models") action:@selector(openModelsTab:) keyEquivalent:@"2"];
    [viewMenu addItemWithTitle:L(@"Einstellungen", @"Settings") action:@selector(openSettingsTab:) keyEquivalent:@"3"];
    [viewMenu addItemWithTitle:L(@"Info", @"About") action:@selector(openAboutTab:) keyEquivalent:@"4"];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItemWithTitle:L(@"Text vergrößern", @"Increase Text Size") action:@selector(menuFontLarger:) keyEquivalent:@"+"];
    [viewMenu addItemWithTitle:L(@"Text verkleinern", @"Decrease Text Size") action:@selector(menuFontSmaller:) keyEquivalent:@"-"];
    [viewMenu addItemWithTitle:L(@"Standard-Textgröße", @"Default Text Size") action:@selector(menuFontReset:) keyEquivalent:@"0"];
    viewItem.submenu = viewMenu;
    [mainMenu addItem:viewItem];

    NSMenuItem *winItem = [[NSMenuItem alloc] init];
    NSMenu *winMenu = [[NSMenu alloc] initWithTitle:L(@"Fenster", @"Window")];
    [winMenu addItemWithTitle:L(@"Schließen", @"Close") action:@selector(performClose:) keyEquivalent:@"w"];
    [winMenu addItemWithTitle:L(@"Minimieren", @"Minimize") action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    winItem.submenu = winMenu;
    [mainMenu addItem:winItem];

    NSMenuItem *helpItem = [[NSMenuItem alloc] init];
    NSMenu *helpMenu = [[NSMenu alloc] initWithTitle:L(@"Hilfe", @"Help")];
    [helpMenu addItemWithTitle:L(@"KittenReader Anleitung…", @"KittenReader Guide…") action:@selector(openGuideModal:) keyEquivalent:@"?"];
    helpItem.submenu = helpMenu;
    [mainMenu addItem:helpItem];

    [NSApp setMainMenu:mainMenu];
}

- (void)buildStatusItem {
    if (!_statusItem) {
        _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        _statusItem.button.image = createKittenMenuBarIcon();
        _statusItem.button.image.accessibilityDescription = @"KittenReader";
        if (!_statusItem.button.image) _statusItem.button.title = @"KT";
        _statusItem.button.toolTip = [NSString stringWithFormat:@"KittenReader v%@", kAppVersion];
    }
    NSMenu *menu = [[NSMenu alloc] init];
    menu.delegate = self;
    [menu addItemWithTitle:L(@"KittenReader öffnen", @"Open KittenReader") action:@selector(showWindow:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    NSString *prepLbl = [self prepareHotKeyLabel];
    NSString *togLbl = [self toggleHotKeyLabel];
    _statusToggleItem = [menu addItemWithTitle:[NSString stringWithFormat:L(@"Sofort vorlesen (%@)", @"Speak Now (%@)"), togLbl]
                                        action:@selector(toggleSpeakingGlobal:) keyEquivalent:@""];
    [menu addItemWithTitle:[NSString stringWithFormat:L(@"Im Overlay laden (%@)", @"Load in Overlay (%@)"), prepLbl]
                    action:@selector(prepareClipboardForReading:) keyEquivalent:@""];
    [menu addItemWithTitle:L(@"Overlay-Vorschau", @"Preview Overlay") action:@selector(previewOverlay:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:L(@"Einstellungen…", @"Settings…") action:@selector(openSettingsTab:) keyEquivalent:@""];
    [menu addItemWithTitle:L(@"Über KittenReader", @"About KittenReader") action:@selector(openAboutTab:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:L(@"Beenden", @"Quit") action:@selector(quitApp:) keyEquivalent:@"q"];
    _statusItem.menu = menu;
}

- (void)menuWillOpen:(NSMenu *)menu {
    if (menu == _statusItem.menu && _statusToggleItem) {
        NSString *togLbl = [self toggleHotKeyLabel];
        _statusToggleItem.title = _speaking
            ? [NSString stringWithFormat:L(@"Pausieren (%@)", @"Pause (%@)"), togLbl]
            : [NSString stringWithFormat:L(@"Sofort vorlesen (%@)", @"Speak Now (%@)"), togLbl];
    }
}

- (void)toggleSpeakingGlobal:(id)sender {
    (void)sender;
    [self handleGlobalHotKeyId:2];
}

- (void)menuSpeakFromTab:(id)sender {
    (void)sender;
    if (_speaking) {
        [self stopSpeakingAtWord:-1];
        return;
    }
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenSpeakFromTab && window.__kittenSpeakFromTab();" completionHandler:nil];
}

- (void)showWindow:(id)sender {
    [_window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self updateOverlayVisibilityForWindowState];
}
- (void)hideWindow:(id)sender {
    [_window orderOut:nil];
    [self updateOverlayVisibilityForWindowState];
}
- (void)openReadTab:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenSwitchTab && window.__kittenSwitchTab('read');" completionHandler:nil];
}
- (void)openModelsTab:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenSwitchTab && window.__kittenSwitchTab('models');" completionHandler:nil];
}
- (void)openSettingsTab:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenSwitchTab && window.__kittenSwitchTab('settings');" completionHandler:nil];
}
- (void)openAboutTab:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenSwitchTab && window.__kittenSwitchTab('about');" completionHandler:nil];
}
- (void)openGuideModal:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenOpenGuide && window.__kittenOpenGuide(true);" completionHandler:nil];
}
- (void)menuImportDocument:(id)sender {
    [self showWindow:nil];
    [self importDocumentFromPanel];
}
- (void)menuFindInReader:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenOpenFind && window.__kittenOpenFind();" completionHandler:nil];
}
- (void)menuExportAudio:(id)sender {
    [self showWindow:nil];
    [_webView evaluateJavaScript:@"window.__kittenRequestExport && window.__kittenRequestExport();" completionHandler:nil];
}
- (void)menuFontLarger:(id)sender {
    [_webView evaluateJavaScript:@"window.__kittenStepFontSize && window.__kittenStepFontSize(1);" completionHandler:nil];
}
- (void)menuFontSmaller:(id)sender {
    [_webView evaluateJavaScript:@"window.__kittenStepFontSize && window.__kittenStepFontSize(-1);" completionHandler:nil];
}
- (void)menuFontReset:(id)sender {
    [_webView evaluateJavaScript:@"window.__kittenStepFontSize && window.__kittenStepFontSize(0);" completionHandler:nil];
}
- (void)readClipboard:(id)sender {
    (void)sender;
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    _lastConsumedPasteboardChangeCount = pb.changeCount;
    NSDictionary *payload = extractPayloadFromPasteboard(pb);
    NSString *pkind = payload[@"kind"] ?: @"";
    if ([pkind isEqualToString:@"url"] || [pkind isEqualToString:@"file"] || [pkind isEqualToString:@"html"]) {
        BOOL revealHUD = ![self isMainWindowFrontmost] && ![[self selectedOverlayVisibility] isEqualToString:@"off"];
        [self handleIncomingPayload:payload revealOverlay:revealHUD switchToReadTab:YES autoSpeak:YES];
        return;
    }
    NSString *clip = payload[@"text"] ?: @"";
    [self speakText:clip startWord:0 source:@"clipboard" overrideClone:nil];
}
- (void)stopSpeaking:(id)sender {
    [self stopSpeakingAtWord:-1];
}
- (NSString *)previewSampleText {
    return L(
        @"Vorschau des schwebenden KittenReader HUDs. Klicke auf ein beliebiges Wort, um dort zu starten, oder wechsle oben rechts in den kompakten Mini-Modus.",
        @"Preview of the floating KittenReader HUD. Click any word to start speaking there, or switch to compact Mini mode at the top right.");
}

- (void)previewOverlay:(id)sender {
    [self cancelOverlayAutoHide];
    _inPreview = YES;
    if (_speaking) {
        _previewShowsSample = NO;
        NSDictionary *syncChunk = [self currentSyncedChunkForOverlay];
        [_overlay showWithPayload:[self overlayPayloadWithChunk:syncChunk] animated:YES];
        [self scheduleOverlayAutoHide:5.5];
        return;
    }
    _previewShowsSample = YES;
    _chunkSeq++;
    NSDictionary *snap = @{@"status": @"snapshot", @"wordStart": @0, @"wordEnd": @11, @"highlightWord": @4, @"seq": @(_chunkSeq)};
    NSMutableDictionary *payload = [[self overlayPayloadWithChunk:snap] mutableCopy];
    payload[@"voice"] = [self activeClonedVoice][@"name"] ?: [self selectedVoice];
    payload[@"model"] = [self currentModelInfo][@"short"];
    payload[@"speed"] = @([self selectedSpeed]);
    payload[@"text"] = [self previewSampleText];
    payload[@"bookmarkWord"] = @4;
    payload[@"rangeEnd"] = @4;
    payload[@"speaking"] = @YES;
    payload[@"paused"] = @NO;
    [_overlay showWithPayload:payload animated:YES];
    [self scheduleOverlayAutoHide:5.5];
}

- (void)quitApp:(id)sender {
    [NSApp terminate:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self uninstallGlobalHotKeys];
    [_speedRestartTimer invalidate];
    _speedRestartTimer = nil;
    if (_previewTask && _previewTask.isRunning) { [_previewTask terminate]; _previewTask = nil; }
    if (_downloadTask && _downloadTask.isRunning) { [_downloadTask terminate]; _downloadTask = nil; }
    if (_importTask && _importTask.isRunning) { [_importTask terminate]; _importTask = nil; }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
    [_recTimer invalidate];
    _recTimer = nil;
    if (_micRecorder) {
        _micRecorder.delegate = nil;
        if (_micRecorder.isRecording) [_micRecorder stop];
        _micRecorder = nil;
    }
    if (_recordingPath.length > 0 && isOwnedVoiceSamplePath(_recordingPath)) {
        [[NSFileManager defaultManager] removeItemAtPath:_recordingPath error:nil];
        _recordingPath = nil;
    }
    [self stopPendingSamplePlayback];
    [self cleanupUnsavedRecordingFile];
    [_audioStreamer teardown];
    _audioStreamer = nil;
    [self cancelOverlayAutoHide];
    [_overlay teardown];
    [_urlSession invalidateAndCancel];
    if (_stateWatcher) { dispatch_source_cancel(_stateWatcher); _stateWatcher = nil; }
    [_webView.configuration.userContentController removeScriptMessageHandlerForName:@"kitten"];
    if (NSProcessInfo.processInfo.environment[@"KITTEN_SNAPSHOT_DIR"].length == 0) {
        NSTask *stop = [[NSTask alloc] init];
        stop.executableURL = [NSURL fileURLWithPath:kittenReadBinaryPath()];
        stop.arguments = @[@"--stop-daemon"];
        stop.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        stop.standardError = [NSFileHandle fileHandleWithNullDevice];
        if ([stop launchAndReturnError:nil]) [stop waitUntilExit];
    }
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    [sender orderOut:nil];
    [self updateOverlayVisibilityForWindowState];
    return NO;
}
- (void)windowDidMiniaturize:(NSNotification *)notification {
    [self updateOverlayVisibilityForWindowState];
}
- (void)windowDidDeminiaturize:(NSNotification *)notification {
    [self updateOverlayVisibilityForWindowState];
}
- (void)appFocusDidChange:(NSNotification *)notification {
    (void)notification;
    [self updateOverlayVisibilityForWindowState];
    if ([NSApp isActive] && _webReady) {
        _lastAccessibilityGranted = AXIsProcessTrusted();
        [self pushState];
    }
}
- (void)systemAppearanceDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self applyAppearance];
        [self pushState];
    });
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    if (!flag) [self showWindow:nil];
    return YES;
}

- (void)application:(NSApplication *)application openURLs:(NSArray<NSURL *> *)urls {
    (void)application;
    for (NSURL *u in urls) {
        if (!u.isFileURL || u.path.length == 0) continue;
        if (![[NSFileManager defaultManager] fileExistsAtPath:u.path]) continue;
        if (_webReady) {
            [self showWindow:nil];
            [self handleIncomingPayload:@{@"kind": @"file", @"path": u.path} revealOverlay:NO switchToReadTab:YES];
        } else {
            _pendingOpenURL = u;
        }
        break;
    }
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _bookmarkWord = -1;
    _bookmarkRangeEnd = -1;
    _speedRestartAnchorWord = -1;
    _lastConsumedPasteboardChangeCount = [NSPasteboard generalPasteboard].changeCount;
    _lastAccessibilityGranted = AXIsProcessTrusted();
    _controlQueue = dispatch_queue_create("com.kittenreader.control", DISPATCH_QUEUE_SERIAL);
    _installedKittenML = @"0.9.8";
    _pythonVersion = @"3.12";
    [self syncReadyStatusIfIdle];
    _updateState = [@{
        @"checking": @NO, @"installing": @NO, @"updateAvailable": @NO,
        @"currentVersion": @"0.9.8", @"latestVersion": @"",
        @"lastChecked": @"", @"message": @"", @"error": @"", @"installError": @""
    } mutableCopy];
    [self hydrateCachedUpdateState];
    _urlSession = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];

    _provider = [[KittenServiceProvider alloc] init];
    _provider.appDelegate = self;
    [NSApp setServicesProvider:_provider];
    NSUpdateDynamicServices();

    _overlay = [[FloatingOverlayController alloc] init];
    _overlay.delegate = self;
    _audioStreamer = [[KittenAudioStreamer alloc] init];
    [_audioStreamer start];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(appFocusDidChange:) name:NSApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:self selector:@selector(appFocusDidChange:) name:NSApplicationDidResignActiveNotification object:nil];
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(systemAppearanceDidChange:)
                                                            name:@"AppleInterfaceThemeChangedNotification"
                                                          object:nil];

    [self applyAppearance];
    [self buildMainMenu];
    [self buildStatusItem];

    NSRect frame = NSMakeRect(0, 0, 780, 620);
    NSWindowStyleMask style = (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                               NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                               NSWindowStyleMaskFullSizeContentView);
    _window = [[NSWindow alloc] initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"KittenReader";
    _window.titleVisibility = NSWindowTitleHidden;
    _window.titlebarAppearsTransparent = YES;
    _window.movableByWindowBackground = NO;
    _window.minSize = NSMakeSize(660, 490);
    _window.releasedWhenClosed = NO;
    _window.delegate = self;
    [_window center];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    WeakScriptProxy *proxy = [[WeakScriptProxy alloc] initWithTarget:self];
    [cfg.userContentController addScriptMessageHandler:proxy name:@"kitten"];

    _webView = [[KittenWebView alloc] initWithFrame:_window.contentView.bounds configuration:cfg];
    _webView.acceptsFirstClick = NO;
    _webView.allowTitlebarDoubleClickZoom = YES;
    __weak typeof(self) weakSelf = self;
    _webView.shouldDragAtPoint = ^BOOL(NSPoint pt) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_window || s->_guideModalOpen) return NO;
        CGFloat w = s->_webView.bounds.size.width;
        // Native Apple app titlebar drag strip ONLY at the top edge (preserves 6px resize border & traffic lights)
        CGFloat topMaxY = (pt.x < 196.0) ? 38.0 : 32.0;
        return (pt.y >= 6.0 && pt.y <= topMaxY && pt.x >= 7.0 && pt.x <= (w - 7.0));
    };
    _webView.onExternalDragHover = ^(BOOL hovering) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s->_webReady || !s->_webView) return;
        NSString *js = hovering
            ? @"window.__kittenDropHover && window.__kittenDropHover(true);"
            : @"window.__kittenDropHover && window.__kittenDropHover(false);";
        [s->_webView evaluateJavaScript:js completionHandler:nil];
    };
    _webView.onExternalPayloadDrop = ^BOOL(NSDictionary *payload) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !payload) return NO;
        [s handleIncomingPayload:payload revealOverlay:NO switchToReadTab:YES];
        return YES;
    };
    _webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _webView.navigationDelegate = self;
    [_webView setValue:@NO forKey:@"drawsBackground"];
    _window.contentView = _webView;

    NSString *uiDir = [[NSBundle mainBundle] pathForResource:@"ui" ofType:nil];
    if (!uiDir) uiDir = [projectHomeDir() stringByAppendingPathComponent:@"ui"];
    NSURL *indexURL = [NSURL fileURLWithPath:[uiDir stringByAppendingPathComponent:@"index.html"]];
    [_webView loadFileURL:indexURL allowingReadAccessToURL:[NSURL fileURLWithPath:uiDir]];

    [self showWindow:nil];

    BOOL snapMode = (NSProcessInfo.processInfo.environment[@"KITTEN_SNAPSHOT_DIR"].length > 0);
    if (!snapMode) {
        [self installGlobalHotKeys];
        [self startLiveStateWatcher];
        _warmingUp = YES;
        _engineProbing = YES;
        _busy = YES;
        _statusText = [NSString stringWithFormat:L(@"Lädt %@ (lokal)…", @"Loading %@ (local)…"), [self activeDisplayModelName]];
        [self probeInstalledVersions:^{
            [self pushState];
            [self checkForUpdatesManual:NO]; // 1x daily automatic check (zero network if <24h or disabled!)
        }];
        [self runKittenArgs:@[@"--warmup"] stdinText:nil completion:^(int code, NSString *err) {
            self->_warmingUp = NO;
            if (code == 0) {
                if (![[self selectedIdleTtlMode] isEqualToString:@"auto"]) {
                    [self applyIdleTtlToDaemon:nil];
                } else {
                    [self probeEngineStatus:nil];
                }
            } else {
                self->_engineProbing = NO;
            }
            if (!self->_speaking) {
                self->_busy = NO;
                self->_statusError = (code != 0);
                if (code == 0) {
                    [self syncReadyStatusIfIdle];
                } else {
                    self->_statusText = [NSString stringWithFormat:L(@"Fehler: %@", @"Error: %@"), err];
                }
            }
            [self pushState];
        }];
    }
}

@end

int main(int argc, const char *argv[]) {
    signal(SIGPIPE, SIG_IGN);
    @autoreleasepool {
        if (argc == 5 && strcmp(argv[1], "--time-stretch") == 0) {
            NSString *inPath = [NSString stringWithUTF8String:argv[2]];
            NSString *outPath = [NSString stringWithUTF8String:argv[3]];
            float rate = (float)atof(argv[4]);
            return timeStretchWavOffline(inPath, outPath, rate) ? 0 : 1;
        }
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
