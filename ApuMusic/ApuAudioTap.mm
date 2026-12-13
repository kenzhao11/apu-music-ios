#import "ApuAudioTap.h"
#import <os/log.h>
#import <stdlib.h>
#import <string.h>
#import <math.h>

/// 音效日志：Console.app 里按 subsystem=ApuMusic / category=effect 过滤。
/// build20 真机要求 tap 全生命周期可证：init/prepare/首次 process/apply
/// 结果都在这里，privacy 全部 public，方便 Pinky 抓日志验收。
static os_log_t ApuTapLog(void) {
    static os_log_t log = os_log_create("ApuMusic", "effect");
    return log;
}

#define AP_MAX_BANDS 12

typedef struct {
    double b0, b1, b2, a1, a2;
    double x1, x2, y1, y2;
} ApuBiquad;

typedef struct {
    int bandCount;
    double frequencies[AP_MAX_BANDS];
    double gainsDB[AP_MAX_BANDS];
    double qs[AP_MAX_BANDS];
    int kinds[AP_MAX_BANDS];
    double thresholdDB, ratio, attackMs, releaseMs;
    double makeupLin, widen, crossfeed, virtualBass, ceilingLin;
    double sampleRate;
    ApuBiquad eq[2][AP_MAX_BANDS];
    double envLin;
    double lpState;
    double prevL, prevR;
    int loggedFirstProcess;
    long long processedFrames;
} ApuTapState;

static double ApuDbToLin(double db) { return pow(10.0, db / 20.0); }

static void ApuComputeBiquad(ApuBiquad *bi, double freq, double gainDB, double q, int kind, double sr) {
    double A = pow(10.0, gainDB / 40.0);
    double w = 2.0 * M_PI * freq / sr;
    double cosw = cos(w);
    double sinw = sin(w);
    double b0 = 1, b1 = 0, b2 = 0, a0 = 1, a1 = 0, a2 = 0;
    if (kind == 1) { // peaking
        double alpha = sinw / (2.0 * q);
        b0 = 1 + alpha * A;
        b1 = -2 * cosw;
        b2 = 1 - alpha * A;
        a0 = 1 + alpha / A;
        a1 = -2 * cosw;
        a2 = 1 - alpha / A;
    } else if (kind == 0) { // low shelf, S = 1
        double alpha = sinw / 2.0 * sqrt((A + 1.0 / A) * 2.0 - 2.0);
        double sq = sqrt(A);
        b0 = A * ((A + 1) - (A - 1) * cosw + 2 * sq * alpha);
        b1 = 2 * A * ((A - 1) - (A + 1) * cosw);
        b2 = A * ((A + 1) - (A - 1) * cosw - 2 * sq * alpha);
        a0 = (A + 1) + (A - 1) * cosw + 2 * sq * alpha;
        a1 = -2 * ((A - 1) + (A + 1) * cosw);
        a2 = (A + 1) + (A - 1) * cosw - 2 * sq * alpha;
    } else { // high shelf, S = 1
        double alpha = sinw / 2.0 * sqrt((A + 1.0 / A) * 2.0 - 2.0);
        double sq = sqrt(A);
        b0 = A * ((A + 1) + (A - 1) * cosw + 2 * sq * alpha);
        b1 = -2 * A * ((A - 1) + (A + 1) * cosw);
        b2 = A * ((A + 1) + (A - 1) * cosw - 2 * sq * alpha);
        a0 = (A + 1) - (A - 1) * cosw + 2 * sq * alpha;
        a1 = 2 * ((A - 1) - (A + 1) * cosw);
        a2 = (A + 1) - (A - 1) * cosw - 2 * sq * alpha;
    }
    bi->b0 = b0 / a0; bi->b1 = b1 / a0; bi->b2 = b2 / a0;
    bi->a1 = a1 / a0; bi->a2 = a2 / a0;
    bi->x1 = bi->x2 = bi->y1 = bi->y2 = 0;
}

static double ApuRunBiquad(ApuBiquad *bi, double x) {
    double y = bi->b0 * x + bi->b1 * bi->x1 + bi->b2 * bi->x2 - bi->a1 * bi->y1 - bi->a2 * bi->y2;
    bi->x2 = bi->x1; bi->x1 = x;
    bi->y2 = bi->y1; bi->y1 = y;
    return y;
}

static void ApuTapInit(MTAudioProcessingTapRef tap, void *clientInfo, void **tapStorage) {
    (void)tap;
    *tapStorage = clientInfo;
    ApuTapState *st = (ApuTapState *)clientInfo;
    os_log_info(ApuTapLog(), "tap init bands=%d makeupDB=%.1f widen=%.2f virtualBass=%.2f",
                st ? st->bandCount : 0, st ? 20.0 * log10(st->makeupLin > 0 ? st->makeupLin : 1) : 0,
                st ? st->widen : 0, st ? st->virtualBass : 0);
}

static void ApuTapPrepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames,
                          const AudioStreamBasicDescription *format) {
    (void)maxFrames;
    ApuTapState *st = (ApuTapState *)MTAudioProcessingTapGetStorage(tap);
    if (!st) return;
    st->sampleRate = format->mSampleRate;
    for (int ch = 0; ch < 2; ch++) {
        for (int i = 0; i < st->bandCount; i++) {
            ApuComputeBiquad(&st->eq[ch][i], st->frequencies[i], st->gainsDB[i], st->qs[i], st->kinds[i], st->sampleRate);
        }
    }
    st->envLin = 0;
    st->lpState = 0;
    st->prevL = st->prevR = 0;
    st->loggedFirstProcess = 0;
    st->processedFrames = 0;
    os_log_info(ApuTapLog(), "tap prepare sampleRate=%.0f bands=%d maxFrames=%ld", format->mSampleRate, st->bandCount, (long)maxFrames);
}

static double ApuLimit(ApuTapState *st, double x) {
    double c = st->ceilingLin;
    double ax = fabs(x);
    if (ax > c) {
        x = (x > 0 ? c : -c) + (x > 0 ? 1 : -1) * (ax - c) * 0.05;
        if (fabs(x) > c) x = (x > 0 ? c : -c);
    }
    return x;
}

static UInt32 ApuListChannelCount(const AudioBufferList *list) {
    UInt32 total = 0;
    for (UInt32 b = 0; b < list->mNumberBuffers; b++) total += list->mBuffers[b].mNumberChannels;
    return total;
}

static BOOL ApuListIsInterleaved(const AudioBufferList *list) {
    return list->mNumberBuffers == 1 && list->mBuffers[0].mNumberChannels > 1;
}

static float ApuReadChannelSample(const AudioBufferList *list, UInt32 channel, CMItemCount frame) {
    if (ApuListIsInterleaved(list)) {
        return ((const float *)list->mBuffers[0].mData)[frame * list->mBuffers[0].mNumberChannels + channel];
    }
    UInt32 acc = 0;
    for (UInt32 b = 0; b < list->mNumberBuffers; b++) {
        UInt32 n = list->mBuffers[b].mNumberChannels;
        if (channel < acc + n) return ((const float *)list->mBuffers[b].mData)[frame * n + (channel - acc)];
        acc += n;
    }
    return 0;
}

static void ApuWriteChannelSample(AudioBufferList *list, UInt32 channel, CMItemCount frame, float value) {
    if (ApuListIsInterleaved(list)) {
        ((float *)list->mBuffers[0].mData)[frame * list->mBuffers[0].mNumberChannels + channel] = value;
        return;
    }
    UInt32 acc = 0;
    for (UInt32 b = 0; b < list->mNumberBuffers; b++) {
        UInt32 n = list->mBuffers[b].mNumberChannels;
        if (channel < acc + n) {
            // Planar buffers here carry one channel each; if a buffer were
            // multi-channel planar-style, the channel offset is within it.
            ((float *)list->mBuffers[b].mData)[frame * n + (channel - acc)] = value;
            return;
        }
        acc += n;
    }
}

static void ApuTapProcess(MTAudioProcessingTapRef tap, long numberFrames,
                          unsigned int flags, AudioBufferList *bufferListInOut,
                          long *numberValidFrames, unsigned int *flagsOut) {
    (void)flags;
    ApuTapState *st = (ApuTapState *)MTAudioProcessingTapGetStorage(tap);
    if (numberValidFrames) *numberValidFrames = 0;
    if (flagsOut) *flagsOut = 0;
    if (!st || !bufferListInOut || bufferListInOut->mNumberBuffers == 0 || numberFrames <= 0) return;
    // The output buffer list arrives unfilled (mData pointers NULL): the
    // source frames must be pulled via MTAudioProcessingTapGetSourceAudio,
    // which fills bufferListInOut in place and reports the frames actually
    // provided (may be fewer than requested near stream/boundary ends)
    // plus source flags (StartOfStream after a discontinuity, EndOfStream
    // at the end), which we pass straight through on flagsOut.
    CMItemCount validFrames = 0;
    MTAudioProcessingTapFlags sourceFlags = 0;
    OSStatus status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut,
                                                         &sourceFlags, NULL, &validFrames);
    if (status != noErr) return;
    if (numberValidFrames) *numberValidFrames = validFrames;
    if (flagsOut) *flagsOut = (unsigned int)sourceFlags;
    if (validFrames <= 0) return;
    st->processedFrames += (long long)validFrames;
    if (!st->loggedFirstProcess) {
        st->loggedFirstProcess = 1;
        os_log_info(ApuTapLog(), "tap first process requested=%ld valid=%ld flags=%u channels=%u",
                    numberFrames, (long)validFrames, sourceFlags, ApuListChannelCount(bufferListInOut));
    }
    if ((flags & kMTAudioProcessingTapFlag_StartOfStream) || (sourceFlags & kMTAudioProcessingTapFlag_StartOfStream)) {
        // New/resumed stream: discard filter history so the first output
        // sample corresponds to the first source sample.
        for (int ch = 0; ch < 2; ch++) {
            for (int b = 0; b < st->bandCount; b++) {
                st->eq[ch][b].x1 = st->eq[ch][b].x2 = st->eq[ch][b].y1 = st->eq[ch][b].y2 = 0;
            }
        }
        st->envLin = 0;
        st->lpState = 0;
        st->prevL = st->prevR = 0;
    }
    AudioBufferList *sourceBufferList = bufferListInOut;
    UInt32 srcChannels = ApuListChannelCount(sourceBufferList);
    UInt32 dstChannels = ApuListChannelCount(bufferListInOut);
    if (srcChannels == 0 || dstChannels == 0) return;

    double sr = st->sampleRate > 0 ? st->sampleRate : 48000.0;
    double attackCoeff = exp(-1.0 / (st->attackMs * 0.001 * sr));
    double releaseCoeff = exp(-1.0 / (st->releaseMs * 0.001 * sr));
    double lpCoeff = 1.0 - exp(-2.0 * M_PI * 250.0 / sr);
    double thrLin = pow(10.0, st->thresholdDB / 20.0);

    for (CMItemCount i = 0; i < validFrames; i++) {
        // Read both channels before writing any: when the source list
        // aliases the output list this keeps the sample swap safe.
        double inL = ApuReadChannelSample(sourceBufferList, 0, i);
        double inR = srcChannels > 1 ? ApuReadChannelSample(sourceBufferList, 1, i) : inL;

        double mid = (inL + inR) * 0.5;
        double vb = 0;
        if (st->virtualBass > 0.001) {
            st->lpState += lpCoeff * (mid - st->lpState);
            vb = st->virtualBass * 0.55 * tanh(st->lpState * 2.4);
        }
        double l = inL + vb;
        double r = inR + vb;
        for (int b = 0; b < st->bandCount; b++) {
            l = ApuRunBiquad(&st->eq[0][b], l);
            r = ApuRunBiquad(&st->eq[1][b], r);
        }
        if (st->widen > 0.001) {
            double m = (l + r) * 0.5;
            double s = (l - r) * 0.5 * (1.0 + st->widen);
            l = m + s;
            r = m - s;
        }
        double outL = l, outR = r;
        if (st->crossfeed > 0.001) {
            outL = l - st->crossfeed * st->prevR;
            outR = r - st->crossfeed * st->prevL;
        }
        st->prevL = l;
        st->prevR = r;

        double level = fabs(outL) > fabs(outR) ? fabs(outL) : fabs(outR);
        double coeff = level > st->envLin ? attackCoeff : releaseCoeff;
        st->envLin = coeff * st->envLin + (1.0 - coeff) * level;
        double gain = st->makeupLin;
        if (st->envLin > thrLin && st->ratio > 1.0) {
            double envDB = 20.0 * log10(st->envLin > 1e-12 ? st->envLin : 1e-12);
            double outDB = st->thresholdDB + (envDB - st->thresholdDB) / st->ratio;
            gain *= pow(10.0, (outDB - envDB) / 20.0);
        }
        double fl = ApuLimit(st, outL * gain);
        double fr = ApuLimit(st, outR * gain);

        ApuWriteChannelSample(bufferListInOut, 0, i, (float)fl);
        if (dstChannels > 1) ApuWriteChannelSample(bufferListInOut, 1, i, (float)fr);
    }
}

/// build20: 状态只在 finalize 释放。unprepare 之后同一个 tap 可能被再次
/// prepare（seek、路由变化），旧实现在 unprepare 里 free 会让再 prepare
/// 读写已释放内存；这里只重置瞬态状态，参数（bandCount/频点/增益）保留，
/// prepare 时按新采样率重算系数。
static void ApuTapUnprepare(MTAudioProcessingTapRef tap) {
    ApuTapState *st = (ApuTapState *)MTAudioProcessingTapGetStorage(tap);
    os_log_info(ApuTapLog(), "tap unprepare (state kept for re-prepare)");
    if (!st) return;
    for (int ch = 0; ch < 2; ch++) {
        for (int b = 0; b < st->bandCount; b++) {
            st->eq[ch][b].x1 = st->eq[ch][b].x2 = st->eq[ch][b].y1 = st->eq[ch][b].y2 = 0;
        }
    }
    st->envLin = 0;
    st->lpState = 0;
    st->prevL = st->prevR = 0;
    st->loggedFirstProcess = 0;
}

static void ApuTapFinalize(MTAudioProcessingTapRef tap) {
    ApuTapState *st = (ApuTapState *)MTAudioProcessingTapGetStorage(tap);
    os_log_info(ApuTapLog(), "tap finalize (state freed)");
    free(st);
}

MTAudioProcessingTapRef ApuAudioTapCreateFlat(
    int bandCount, const double *frequencies, const double *gainsDB, const double *qs,
    const int *kinds, double thresholdDB, double ratio, double attackMs, double releaseMs,
    double makeupDB, double widen, double crossfeed, double virtualBass, double ceilingDB) {
    ApuTapState *st = (ApuTapState *)calloc(1, sizeof(ApuTapState));
    if (!st) return NULL;
    int n = bandCount < 0 ? 0 : (bandCount > AP_MAX_BANDS ? AP_MAX_BANDS : bandCount);
    st->bandCount = n;
    for (int i = 0; i < n; i++) {
        st->frequencies[i] = frequencies ? frequencies[i] : 1000;
        st->gainsDB[i] = gainsDB ? gainsDB[i] : 0;
        st->qs[i] = qs ? qs[i] : 1.0;
        st->kinds[i] = kinds ? kinds[i] : 1;
    }
    st->thresholdDB = thresholdDB;
    st->ratio = ratio < 1.0 ? 1.0 : ratio;
    st->attackMs = attackMs > 0.1 ? attackMs : 10;
    st->releaseMs = releaseMs > 1 ? releaseMs : 200;
    st->makeupLin = ApuDbToLin(makeupDB);
    st->widen = widen;
    st->crossfeed = crossfeed;
    st->virtualBass = virtualBass;
    double ceilDB = ceilingDB > -1.0 ? -1.0 : ceilingDB;
    st->ceilingLin = ApuDbToLin(ceilDB);

    MTAudioProcessingTapCallbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.version = kMTAudioProcessingTapCallbacksVersion_0;
    callbacks.clientInfo = st;
    callbacks.init = ApuTapInit;
    callbacks.prepare = ApuTapPrepare;
    callbacks.process = ApuTapProcess;
    callbacks.unprepare = ApuTapUnprepare;
    callbacks.finalize = ApuTapFinalize;

    MTAudioProcessingTapRef tap = NULL;
    OSStatus status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                 kMTAudioProcessingTapCreationFlag_PostEffects, &tap);
    if (status != noErr || !tap) {
        free(st);
        return NULL;
    }
    return tap;
}

void ApuAudioTapRelease(MTAudioProcessingTapRef tap) {
    if (tap) CFRelease(tap);
}

void ApuSetAudioTap(AVMutableAudioMixInputParameters *params, MTAudioProcessingTapRef tap) {
    if (params) params.audioTap = tap;
}

long long ApuAudioTapProcessedFramesForInput(AVMutableAudioMixInputParameters *params) {
    if (!params || !params.audioTap) return 0;
    ApuTapState *st = (ApuTapState *)MTAudioProcessingTapGetStorage(params.audioTap);
    return st ? st->processedFrames : 0;
}
