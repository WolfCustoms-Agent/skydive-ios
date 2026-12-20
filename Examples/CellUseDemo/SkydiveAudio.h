#import <WebRTC/RTCAudioDevice.h>

// The session owner explicitly starts and stops the physical microphone.
// WebRTC negotiation alone must never turn it on.
@interface SkydiveAudio : NSObject <RTCAudioDevice>
- (BOOL)startCapture;
- (void)stopCapture;
// Only during a single, user-enabled confirmation. No second audio session.
- (BOOL)beginVoiceCheck;
- (void)endVoiceCheck;
- (NSInteger)readVoiceSamples:(int16_t * _Nonnull)destination capacity:(NSUInteger)capacity NS_SWIFT_NAME(readVoiceSamples(_:capacity:));
@property(nonatomic,readonly) uint64_t waveformSnapshot;
@property(nonatomic,readonly) NSUInteger inputFrames;
@property(nonatomic,readonly) NSUInteger deliveredFrames;
@property(nonatomic,readonly) BOOL hasSignal;
@property(nonatomic,readonly) int32_t lastStatus;
@end
