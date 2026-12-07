#import <UIKit/UIKit.h>

@class CLXAd;
@class CLXBannerAdView;
@class CLXError;

NS_ASSUME_NONNULL_BEGIN

typedef CLXBannerAdView * _Nullable (^CLXUnityBannerFactory)(void);
typedef UIView * _Nullable (^CLXUnityBannerHost)(void);
typedef void (^CLXUnityBannerLayout)(UIView *banner, UIView *host);
typedef dispatch_block_t _Nonnull (^CLXUnityBannerRetirementScheduler)(dispatch_block_t action);
typedef BOOL (^CLXUnityBannerEventValidity)(void);
typedef void (^CLXUnityBannerEventSink)(NSString *name,
                                     CLXAd * _Nullable ad,
                                     CLXError * _Nullable error,
                                     CLXUnityBannerEventValidity _Nullable isCurrent);

/** Schedules retirement after a display frame and returns a cancellation block. */
dispatch_block_t CLXUnityScheduleBannerRetirement(dispatch_block_t action);

/**
 * Owns the deferred horizontal banners for one ad unit. Slot operations run on the main
 * thread. The event sink checks event validity when a predicate is supplied.
 */
@interface CLXUnityDeferredBannerSlot : NSObject

@property (nonatomic, copy, nullable) NSString *placement;
@property (nonatomic, copy, nullable) NSString *customData;

- (instancetype)initWithAdUnitId:(NSString *)adUnitId
                         factory:(CLXUnityBannerFactory)factory
                            host:(CLXUnityBannerHost)host
                          layout:(CLXUnityBannerLayout)layout
              scheduleRetirement:(CLXUnityBannerRetirementScheduler)scheduleRetirement
                          events:(CLXUnityBannerEventSink)events NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)setExtraParameter:(NSString *)key value:(nullable id)value;
- (void)load;
- (void)show;
- (void)restore;
/**
 * Attaches a selected ad that waited because the host was not in a window. Does nothing while
 * the slot is hidden or once that ad is attached.
 */
- (void)hostDidAppear;
- (void)hide;
- (void)destroy;

@end

NS_ASSUME_NONNULL_END
