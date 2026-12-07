#import "CLXUnityDeferredBannerSlot.h"

#import <CloudXCore/CLXBannerAdView.h>
#import <objc/runtime.h>

@class CLXUnityBannerCandidate;

static char CLXUnityRetiredBannerProxyKey;

@interface CLXUnityDeferredBannerSlot ()

@property (nonatomic, copy, readonly) NSString *adUnitId;
@property (nonatomic, copy, readonly) CLXUnityBannerFactory factory;
@property (nonatomic, copy, readonly) CLXUnityBannerHost host;
@property (nonatomic, copy, readonly) CLXUnityBannerLayout layout;
@property (nonatomic, copy, readonly) CLXUnityBannerRetirementScheduler scheduleRetirement;
@property (nonatomic, copy, readonly) CLXUnityBannerEventSink events;
@property (nonatomic, strong, readonly) NSMutableDictionary<NSString *, NSArray *> *extraWrites;
@property (nonatomic, strong, readonly) NSHashTable<CLXBannerAdView *> *retiredViews;
@property (nonatomic, strong) CLXUnityBannerCandidate *standby;
@property (nonatomic, strong) CLXUnityBannerCandidate *front;
@property (nonatomic, strong) CLXUnityBannerCandidate *retiring;
@property (nonatomic, copy) dispatch_block_t cancelRetirement;
@property (nonatomic, assign) BOOL standbyReady;
@property (atomic, assign) BOOL destroyed;
@property (atomic, strong) NSObject *generation;

- (void)candidate:(CLXUnityBannerCandidate *)candidate didLoadAd:(CLXAd *)ad;
- (void)candidate:(CLXUnityBannerCandidate *)candidate didFailWithError:(CLXError *)error;
- (void)candidate:(CLXUnityBannerCandidate *)candidate event:(NSString *)event ad:(CLXAd *)ad;

@end

@interface CLXUnityBannerCandidate : NSObject <CLXBannerDelegate, CLXAdRevenueDelegate>

@property (nonatomic, weak, readonly) CLXUnityDeferredBannerSlot *owner;
@property (nonatomic, strong, readonly) CLXBannerAdView *view;
@property (nonatomic, strong, readonly) NSObject *generation;
@property (nonatomic, assign) BOOL presented;
@property (atomic, assign) BOOL failed;

- (instancetype)initWithOwner:(CLXUnityDeferredBannerSlot *)owner
                         view:(CLXBannerAdView *)view
                   generation:(NSObject *)generation;
- (void)destroy;
- (void)retireView;

@end

static void CLXUnityBannerOnMain(dispatch_block_t action) {
    if ([NSThread isMainThread]) {
        action();
    } else {
        dispatch_async(dispatch_get_main_queue(), action);
    }
}

@implementation CLXUnityBannerCandidate

- (instancetype)initWithOwner:(CLXUnityDeferredBannerSlot *)owner
                         view:(CLXBannerAdView *)view
                   generation:(NSObject *)generation {
    self = [super init];
    if (self) {
        _owner = owner;
        _view = view;
        _generation = generation;
    }
    return self;
}

- (void)destroy {
    self.view.delegate = nil;
    self.view.revenueDelegate = nil;
    [self.view destroy];
    _view = nil;
}

- (void)retireView {
    /*
     * CloudXCore can retain the wrapper for a revenue callback and resolve
     * its weak revenue delegate after retirement. Keep this proxy with the
     * wrapper until that native reference is released.
     */
    CLXBannerAdView *view = self.view;
    view.delegate = nil;
    _view = nil;
    objc_setAssociatedObject(view, &CLXUnityRetiredBannerProxyKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [view destroy];
}

- (void)didLoadAd:(CLXAd *)ad {
    CLXUnityBannerOnMain(^{
        [self.owner candidate:self didLoadAd:ad];
    });
}

- (void)didFailToLoadAd:(NSString *)adUnitId error:(CLXError *)error {
    CLXUnityBannerOnMain(^{
        [self.owner candidate:self didFailWithError:error];
    });
}

- (void)didClickAd:(CLXAd *)ad {
    [self sendEvent:@"OnBannerAdClickedEvent" ad:ad];
}

- (void)didExpandAd:(CLXAd *)ad {
    [self sendEvent:@"OnBannerAdExpandedEvent" ad:ad];
}

- (void)didCollapseAd:(CLXAd *)ad {
    [self sendEvent:@"OnBannerAdCollapsedEvent" ad:ad];
}

- (void)didPayRevenueForAd:(CLXAd *)ad {
    [self sendEvent:@"OnBannerAdRevenuePaidEvent" ad:ad];
}

- (void)sendEvent:(NSString *)event ad:(CLXAd *)ad {
    CLXUnityBannerOnMain(^{
        [self.owner candidate:self event:event ad:ad];
    });
}

@end

@interface CLXUnityBannerRetirement : NSObject

@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, copy) dispatch_block_t action;
@property (nonatomic, assign) BOOL firstTick;

- (void)start:(dispatch_block_t)action;
- (void)cancel;

@end

@implementation CLXUnityBannerRetirement

- (void)start:(dispatch_block_t)action {
    self.action = action;
    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)cancel {
    [self.displayLink invalidate];
    self.displayLink = nil;
    self.action = nil;
}

- (void)tick:(CADisplayLink *)displayLink {
    /*
     * The first tick precedes that frame's presentation. Keep the old view
     * through that frame, then remove it at the following tick.
     */
    if (!self.firstTick) {
        self.firstTick = YES;
        return;
    }
    dispatch_block_t action = self.action;
    [self cancel];
    if (action) {
        action();
    }
}

@end

dispatch_block_t CLXUnityScheduleBannerRetirement(dispatch_block_t action) {
    CLXUnityBannerRetirement *retirement = [CLXUnityBannerRetirement new];
    [retirement start:action];
    __weak CLXUnityBannerRetirement *weakRetirement = retirement;
    return ^{
        [weakRetirement cancel];
    };
}

static BOOL CLXUnityJSONValuesEqual(id first, id second) {
    if (first == second) {
        return YES;
    }
    if ([first isKindOfClass:NSNumber.class]) {
        if (![second isKindOfClass:NSNumber.class]) {
            return NO;
        }
        CFTypeRef firstNumber = (__bridge CFTypeRef)first;
        CFTypeRef secondNumber = (__bridge CFTypeRef)second;
        BOOL firstIsBoolean = CFGetTypeID(firstNumber) == CFBooleanGetTypeID();
        BOOL secondIsBoolean = CFGetTypeID(secondNumber) == CFBooleanGetTypeID();
        if (firstIsBoolean != secondIsBoolean) {
            return NO;
        }
        if (!firstIsBoolean &&
            CFNumberIsFloatType(firstNumber) != CFNumberIsFloatType(secondNumber)) {
            return NO;
        }
        return [first isEqual:second];
    }
    if ([first isKindOfClass:NSArray.class]) {
        NSArray *firstArray = first;
        NSArray *secondArray = second;
        if (![secondArray isKindOfClass:NSArray.class] || firstArray.count != secondArray.count) {
            return NO;
        }
        for (NSUInteger index = 0; index < firstArray.count; index++) {
            if (!CLXUnityJSONValuesEqual(firstArray[index], secondArray[index])) {
                return NO;
            }
        }
        return YES;
    }
    if ([first isKindOfClass:NSDictionary.class]) {
        NSDictionary *firstDictionary = first;
        NSDictionary *secondDictionary = second;
        if (![secondDictionary isKindOfClass:NSDictionary.class] ||
            firstDictionary.count != secondDictionary.count) {
            return NO;
        }
        for (NSString *key in firstDictionary) {
            if (!CLXUnityJSONValuesEqual(firstDictionary[key], secondDictionary[key])) {
                return NO;
            }
        }
        return YES;
    }
    return [first isEqual:second];
}

@implementation CLXUnityDeferredBannerSlot

- (instancetype)initWithAdUnitId:(NSString *)adUnitId
                         factory:(CLXUnityBannerFactory)factory
                            host:(CLXUnityBannerHost)host
                          layout:(CLXUnityBannerLayout)layout
              scheduleRetirement:(CLXUnityBannerRetirementScheduler)scheduleRetirement
                          events:(CLXUnityBannerEventSink)events {
    self = [super init];
    if (self) {
        _adUnitId = [adUnitId copy];
        _factory = [factory copy];
        _host = [host copy];
        _layout = [layout copy];
        _scheduleRetirement = [scheduleRetirement copy];
        _events = [events copy];
        _extraWrites = [NSMutableDictionary new];
        _retiredViews = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)setExtraParameter:(NSString *)key value:(id)value {
    if (!value || value == NSNull.null) {
        [self.extraWrites removeObjectForKey:key];
        return;
    }

    id latest = self.extraWrites[key].lastObject;
    if (!CLXUnityJSONValuesEqual(latest, value)) {
        self.extraWrites[key] = latest ? @[latest, value] : @[value];
    }
}

- (void)load {
    if (self.destroyed) {
        return;
    }

    NSObject *generation = [NSObject new];
    self.generation = generation;
    [self removeStandby];

    CLXBannerAdView *view = self.factory();
    if (!view) {
        NSLog(@"[CloudX Unity] Deferred banner %@ could not create standby", self.adUnitId);
        [self emit:@"OnBannerAdLoadFailedEvent" ad:nil error:nil generation:generation loaded:nil];
        return;
    }

    CLXUnityBannerCandidate *candidate = [[CLXUnityBannerCandidate alloc] initWithOwner:self
                                                                                view:view
                                                                          generation:generation];
    self.standby = candidate;
    view.delegate = candidate;
    view.revenueDelegate = candidate;
    view.placement = self.placement;
    view.customData = self.customData;
    for (NSString *key in self.extraWrites) {
        for (id value in self.extraWrites[key]) {
            [view setExtraParameter:key value:value];
        }
    }
    [view stopAutoRefresh];
    NSLog(@"[CloudX Unity] Deferred banner %@ loading detached standby", self.adUnitId);
    [view load];
}

- (void)show {
    if (self.standbyReady) {
        CLXUnityBannerCandidate *previous = self.front;
        self.front = self.standby;
        self.standby = nil;
        self.standbyReady = NO;
        if (previous.view.superview) {
            [self removeRetiring];
            self.retiring = previous;
        } else {
            [previous destroy];
        }
        NSLog(@"[CloudX Unity] Deferred banner %@ selected standby", self.adUnitId);
    }
    [self restore];
}

- (void)restore {
    CLXUnityBannerCandidate *candidate = self.front;
    if (!candidate) {
        return;
    }

    /*
     * Unhide before the host check: a show while the host has no window must still hold when
     * it returns, and hostDidAppear attaches only an unhidden view.
     */
    CLXBannerAdView *view = candidate.view;
    view.hidden = NO;
    UIView *host = self.host();
    if (!host) {
        NSLog(@"[CloudX Unity] Deferred banner %@ waiting for host", self.adUnitId);
        return;
    }

    if (view.superview != host) {
        candidate.presented = YES;
        [host addSubview:view];
        if (self.front != candidate) {
            return;
        }
        self.layout(view, host);
        NSLog(@"[CloudX Unity] Deferred banner %@ attached front", self.adUnitId);
    } else {
        [host bringSubviewToFront:view];
    }
    [self scheduleRetiringRemoval];
}

- (void)hostDidAppear {
    CLXBannerAdView *view = self.front.view;
    if (view && !view.hidden && !view.superview) {
        [self restore];
    }
}

- (void)hide {
    [self removeRetiring];
    self.front.view.hidden = YES;
}

- (void)destroy {
    self.destroyed = YES;
    self.generation = nil;
    [[self takeRetiring] destroy];
    [self removeStandby];
    CLXUnityBannerCandidate *front = self.front;
    self.front = nil;
    [front destroy];
    for (CLXBannerAdView *view in self.retiredViews.allObjects) {
        view.revenueDelegate = nil;
        objc_setAssociatedObject(view, &CLXUnityRetiredBannerProxyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [self.retiredViews removeAllObjects];
    [self.extraWrites removeAllObjects];
    self.placement = nil;
    self.customData = nil;
}

- (void)removeStandby {
    CLXUnityBannerCandidate *candidate = self.standby;
    self.standby = nil;
    self.standbyReady = NO;
    [candidate destroy];
}

- (CLXUnityBannerCandidate *)takeRetiring {
    CLXUnityBannerCandidate *retiring = self.retiring;
    self.retiring = nil;
    dispatch_block_t cancel = self.cancelRetirement;
    self.cancelRetirement = nil;
    if (cancel) {
        cancel();
    }
    return retiring;
}

- (void)removeRetiring {
    [self retireCandidate:[self takeRetiring]];
}

- (void)retireCandidate:(CLXUnityBannerCandidate *)candidate {
    if (candidate.presented) {
        [self.retiredViews addObject:candidate.view];
        [candidate retireView];
    } else {
        [candidate destroy];
    }
}

- (void)scheduleRetiringRemoval {
    if (!self.retiring || self.cancelRetirement) {
        return;
    }

    __weak CLXUnityDeferredBannerSlot *weakSelf = self;
    CLXUnityBannerCandidate *retiring = self.retiring;
    __weak CLXUnityBannerCandidate *weakRetiring = retiring;
    dispatch_block_t cancel = self.scheduleRetirement(^{
        CLXUnityDeferredBannerSlot *slot = weakSelf;
        CLXUnityBannerCandidate *expected = weakRetiring;
        if (expected && slot.retiring == expected) {
            [slot removeRetiring];
        }
    });
    if (self.retiring == retiring) {
        self.cancelRetirement = cancel;
    } else {
        cancel();
    }
}

- (void)candidate:(CLXUnityBannerCandidate *)candidate didLoadAd:(CLXAd *)ad {
    if (self.destroyed || self.standby != candidate || self.standbyReady) {
        return;
    }
    self.standbyReady = YES;
    NSLog(@"[CloudX Unity] Deferred banner %@ standby loaded", self.adUnitId);
    [self emit:@"OnBannerAdLoadedEvent" ad:ad error:nil generation:candidate.generation loaded:candidate];
}

- (void)candidate:(CLXUnityBannerCandidate *)candidate didFailWithError:(CLXError *)error {
    if (self.destroyed) {
        return;
    }

    NSObject *generation = self.generation;
    if (self.standby == candidate) {
        NSLog(@"[CloudX Unity] Deferred banner %@ standby failed", self.adUnitId);
        candidate.failed = YES;
        [self removeStandby];
    } else if (self.front == candidate) {
        NSLog(@"[CloudX Unity] Deferred banner %@ front failed after load", self.adUnitId);
        candidate.failed = YES;
        self.front = nil;
        [self retireCandidate:candidate];
        [self scheduleRetiringRemoval];
        if (self.standby) {
            return;
        }
    } else if (self.retiring == candidate) {
        [self removeRetiring];
        return;
    } else {
        return;
    }
    [self emit:@"OnBannerAdLoadFailedEvent" ad:nil error:error generation:generation loaded:nil];
}

- (void)candidate:(CLXUnityBannerCandidate *)candidate event:(NSString *)event ad:(CLXAd *)ad {
    if (self.destroyed || !candidate.presented) {
        return;
    }
    if ([event isEqualToString:@"OnBannerAdRevenuePaidEvent"]) {
        // Accepted revenue belongs to the ad that earned it, even after slot teardown.
        self.events(event, ad, nil, nil);
    } else if (self.front == candidate || self.retiring == candidate) {
        [self emit:event ad:ad error:nil generation:nil loaded:nil];
    }
}

- (void)emit:(NSString *)event
          ad:(CLXAd *)ad
       error:(CLXError *)error
  generation:(NSObject *)generation
      loaded:(CLXUnityBannerCandidate *)loaded {
    __weak CLXUnityDeferredBannerSlot *weakSelf = self;
    self.events(event, ad, error, ^BOOL{
        CLXUnityDeferredBannerSlot *slot = weakSelf;
        return slot && !slot.destroyed && (!generation || slot.generation == generation) && !loaded.failed;
    });
}

@end
