#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Creates an MTAudioProcessingTap implementing the preset chain:
/// virtual bass -> EQ biquads -> stereo widen / crossfeed -> linked
/// compressor with makeup -> limiter (ceiling in dBFS, callers keep <= -1).
/// Band arrays are parallel (freq Hz, gain dB, Q, kind 0=lowShelf 1=peaking
/// 2=highShelf), at most 12 bands. Returns NULL on failure; release with
/// ApuAudioTapRelease.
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

#ifdef __cplusplus
}
#endif
