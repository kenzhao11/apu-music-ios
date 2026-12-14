#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Creates an MTAudioProcessingTap implementing the preset chain:
/// virtual bass -> EQ biquads -> stereo widen / crossfeed -> linked
/// compressor with makeup -> limiter (ceiling in dBFS, callers keep <= -1).
/// Band arrays are parallel (freq Hz, gain dB, Q, kind 0=lowShelf 1=peaking
/// 2=highShelf), at most 12 bands. Returns NULL on failure.
/// Ownership follows the Create rule (+1): C callers release with
/// ApuAudioTapRelease; Swift callers must takeRetainedValue() so ARC
/// balances the creation reference exactly once (do not also call
/// ApuAudioTapRelease on a Swift-retained tap).
MTAudioProcessingTapRef ApuAudioTapCreateFlat(
    int bandCount,
    const double *frequencies,
    const double *gainsDB,
    const double *qs,
    const int *kinds,
    double thresholdDB,
    double ratio,
    double attackMs,
    double releaseMs,
    double makeupDB,
    double widen,
    double crossfeed,
    double virtualBass,
    double ceilingDB);

void ApuAudioTapRelease(MTAudioProcessingTapRef tap);

/// build21: 该 tap 已处理的帧数（0 = 还没处理过）。测试断言「真的挂上并
/// 在处理」用；生产首次 process 日志另行打。tap 由 audioMix 的 input
/// 参数持有（Swift 直接读写 input.audioTapProcessor），此处只按引用查计数。
long long ApuAudioTapProcessedFrames(MTAudioProcessingTapRef tap);

#ifdef __cplusplus
}
#endif
