#include <stddef.h>
float tactra_score(const float *, size_t, const float *, size_t);

#ifdef __OBJC__
#import <Foundation/Foundation.h>
// Private macOS service. Resolve at runtime so missing support disables only keyboard lighting.
@protocol TactraLighting
- (NSArray<NSNumber *> *)copyKeyboardBacklightIDs NS_SWIFT_NAME(ids());
- (BOOL)isKeyboardBuiltIn:(uint64_t)key NS_SWIFT_NAME(builtIn(_:));
- (BOOL)isBacklightSuppressedOnKeyboard:(uint64_t)key NS_SWIFT_NAME(suppressed(_:));
- (float)brightnessForKeyboard:(uint64_t)key NS_SWIFT_NAME(level(_:));
- (BOOL)setBrightness:(float)value fadeSpeed:(int)speed commit:(BOOL)commit forKeyboard:(uint64_t)key NS_SWIFT_NAME(write(_:speed:commit:to:));
@end
static inline id<TactraLighting> _Nullable lightingClient(void) {
  id client = [NSClassFromString(@"KeyboardBrightnessClient") new];
  if (![client respondsToSelector:@selector(copyKeyboardBacklightIDs)] ||
      ![client respondsToSelector:@selector(isKeyboardBuiltIn:)] ||
      ![client respondsToSelector:@selector(isBacklightSuppressedOnKeyboard:)] ||
      ![client respondsToSelector:@selector(brightnessForKeyboard:)] ||
      ![client respondsToSelector:@selector(setBrightness:fadeSpeed:commit:forKeyboard:)]) return nil;
  return client;
}
#endif
