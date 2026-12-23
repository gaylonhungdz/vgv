//
//  VSUnlock40.m
//  Video Star – Multi-Layer unlock (40 layers)
//  Bundle: com.frontierdesign.videostar
//
//  Pure Objective-C runtime hooks (không cần substrate, chạy được cả khi
//  build dylib để chèn bằng ESign / GBox / Azule / TrollStore).
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <StoreKit/StoreKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdarg.h>

static NSMutableSet<NSString *> *gHookedKeys = nil;

#pragma mark - Log

static void VSLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSLog(@"[VS40] %@", msg);

    @try {
        static NSString *logPath = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
            logPath = [docs stringByAppendingPathComponent:@"vs40.log"];
        });
        NSString *line = [msg stringByAppendingString:@"\n"];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
        if (fh) {
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        } else {
            [line writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - Selector tokenizer / matchers

static NSArray<NSString *> *VSTokens(NSString *selName) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableString *cur = [NSMutableString string];
    NSUInteger n = selName.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [selName characterAtIndex:i];
        if (c == ':' || c == '_' || c == ' ') {
            if (cur.length) { [out addObject:cur.lowercaseString]; [cur setString:@""]; }
            continue;
        }
        if (cur.length > 0 && [[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember:c]) {
            unichar prev = [selName characterAtIndex:i - 1];
            BOOL prevLower = [[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:prev];
            BOOL nextLower = (i + 1 < n) &&
                [[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:[selName characterAtIndex:i + 1]];
            if (prevLower || nextLower) {
                [out addObject:cur.lowercaseString];
                [cur setString:@""];
            }
        }
        [cur appendFormat:@"%C", c];
    }
    if (cur.length) [out addObject:cur.lowercaseString];
    return out;
}

static BOOL VSHasToken(NSArray<NSString *> *toks, NSSet<NSString *> *set) {
    for (NSString *t in toks) {
        if ([set containsObject:t]) return YES;
    }
    return NO;
}

static NSSet<NSString *> *VSSet(NSString *csv) {
    return [NSSet setWithArray:[csv componentsSeparatedByString:@" "]];
}

// Token có nghĩa "đã mua / đã mở khoá"
static BOOL VSIsProWord(NSString *t) {
    static NSSet *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = VSSet(@"pro premium prem purchased purchase unlocked unlock subscribed subscription subscribes vip licensed license activated entitled entitlement bought paid supporter fullversion multilayer");
    });
    return [s containsObject:t];
}

static BOOL VSIsBoolPrefix(NSString *t) {
    static NSSet *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = VSSet(@"is has have can could should shall did does will would allow allowed allows enable enabled active activated check valid");
    });
    return [s containsObject:t];
}

// "isPro", "hasPurchased", "canUseLayer" ...
static BOOL VSIsProFlagSelector(NSArray<NSString *> *toks) {
    if (toks.count == 0) return NO;
    // tên viết liền toàn chữ thường: ispro / haspremium / isunlocked...
    if (toks.count == 1) {
        static NSArray<NSString *> *flat;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            flat = @[@"ispro", @"haspro", @"ispremium", @"haspremium", @"isunlocked",
                     @"hasunlocked", @"ispurchased", @"haspurchased", @"issubscribed",
                     @"hassubscription", @"isvip", @"hasvip", @"islicensed", @"isactivated",
                     @"isfullversion", @"ismultilayer", @"hasmultilayer"];
        });
        for (NSString *x in flat) if ([toks[0] isEqualToString:x]) return YES;
        return NO;
    }
    BOOL pro = NO, pre = NO;
    for (NSUInteger i = 0; i < toks.count; i++) {
        if (VSIsProWord(toks[i])) pro = YES;
        if (i == 0 && VSIsBoolPrefix(toks[i])) pre = YES;
    }
    return pro && pre;
}

// "isProLocked", "requiresPurchase", "needsUnlock" -> phải trả NO
static BOOL VSIsNegativeFlagSelector(NSArray<NSString *> *toks) {
    if (toks.count < 2) return NO;
    static NSSet *neg, *need;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        neg  = VSSet(@"locked lock lockedout disabled expired trial hidden blocked");
        need = VSSet(@"need needs require requires must");
    });
    BOOL negHit = VSHasToken(toks, neg);
    BOOL needHit = VSHasToken(toks, need);
    BOOL proHit = NO;
    for (NSString *t in toks) {
        if (VSIsProWord(t)) proHit = YES;
    }
    return (negHit || needHit) && proHit;
}

// "maxLayers", "layerLimit", "maximumLayerCount", "layersAllowed" ...
static BOOL VSIsLayerLimitSelector(NSArray<NSString *> *toks) {
    static NSSet *layerWords, *limitWords;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        layerWords = VSSet(@"layer layers multilayer");
        limitWords = VSSet(@"max maximum limit lim cap quota allowed allow allowance maxcount limitcount countlimit maximumcount freemax");
    });
    return VSHasToken(toks, layerWords) && VSHasToken(toks, limitWords);
}

static BOOL VSIsBoolType(const char *t) {
    return t && (t[0] == 'B' || t[0] == 'c');
}

static BOOL VSIsIntType(const char *t) {
    return t && (t[0] == 'i' || t[0] == 's' || t[0] == 'l' || t[0] == 'q' ||
                 t[0] == 'I' || t[0] == 'S' || t[0] == 'L' || t[0] == 'Q');
}

#pragma mark - Replacement IMPs

static BOOL VSReturnYES(id self, SEL _cmd) { return YES; }
static BOOL VSReturnNO(id self, SEL _cmd)  { return NO; }
static NSInteger VSReturn40(id self, SEL _cmd) { return (NSInteger)40; }

#pragma mark - Swizzling

static BOOL VSHookMethod(Class cls, Method m, IMP replacement, BOOL isMeta) {
    if (!m) return NO;
    const char *cname = class_getName(cls);
    const char *sname = sel_getName(method_getName(m));
    NSString *key = [NSString stringWithFormat:@"%s%s|%s", isMeta ? "+" : "-", cname, sname];
    if ([gHookedKeys containsObject:key]) return NO;
    [gHookedKeys addObject:key];
    method_setImplementation(m, replacement);
    return YES;
}

static BOOL VSNameIsCandidate(NSString *name) {
    NSString *low = name.lowercaseString;
    NSArray *keys = @[@"layer", @"pro", @"unlock", @"purchase", @"premium",
                      @"subscri", @"vip", @"pay", @"buy", @"pack"];
    for (NSString *k in keys) if ([low containsString:k]) return YES;
    return NO;
}

static int VSScanMethodList(Class target, BOOL isMeta, BOOL verbose) {
    unsigned int mcount = 0;
    Method *methods = class_copyMethodList(target, &mcount);
    if (!methods) return 0;

    int hits = 0;
    for (unsigned int j = 0; j < mcount; j++) {
        Method m = methods[j];
        SEL sel = method_getName(m);
        NSString *name = NSStringFromSelector(sel);
        NSArray<NSString *> *toks = VSTokens(name);

        char ret[64] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        unsigned int argc = method_getNumberOfArguments(m) - 2;

        // Chỉ hook getter 0 tham số (an toàn nhất)
        if (argc != 0) {
            if (verbose && VSNameIsCandidate(name)) {
                VSLog(@"cand %s[%s %@] ret='%s' argc=%u (bỏ qua)", isMeta ? "+" : "-",
                      class_getName(target), name, ret, argc);
            }
            continue;
        }

        if (VSIsBoolType(ret)) {
            if (VSIsProFlagSelector(toks)) {
                if (VSHookMethod(target, m, (IMP)VSReturnYES, isMeta)) {
                    hits++;
                    VSLog(@"hook %s[%s %@] -> YES", isMeta ? "+" : "-", class_getName(target), name);
                }
                continue;
            }
            if (VSIsNegativeFlagSelector(toks)) {
                if (VSHookMethod(target, m, (IMP)VSReturnNO, isMeta)) {
                    hits++;
                    VSLog(@"hook %s[%s %@] -> NO", isMeta ? "+" : "-", class_getName(target), name);
                }
                continue;
            }
        } else if (VSIsIntType(ret) && VSIsLayerLimitSelector(toks)) {
            if (VSHookMethod(target, m, (IMP)VSReturn40, isMeta)) {
                hits++;
                VSLog(@"hook %s[%s %@] -> 40", isMeta ? "+" : "-", class_getName(target), name);
            }
            continue;
        }

        if (verbose && VSNameIsCandidate(name)) {
            VSLog(@"cand %s[%s %@] ret='%s' (chưa khớp)", isMeta ? "+" : "-",
                  class_getName(target), name, ret);
        }
    }
    free(methods);
    return hits;
}

static BOOL VSIsAppImage(const char *img) {
    if (!img) return NO;
    NSString *s = [NSString stringWithUTF8String:img];
    NSString *bundlePath = [NSBundle mainBundle].bundlePath;
    if (bundlePath.length && [s hasPrefix:bundlePath]) return YES;
    NSString *exeDir = [[NSBundle mainBundle].executablePath stringByDeletingLastPathComponent];
    if (exeDir.length && [s hasPrefix:exeDir]) return YES;
    return NO;
}

static int VSScanAppClasses(BOOL verbose) {
    if (!gHookedKeys) gHookedKeys = [NSMutableSet set];

    int total = 0, hits = 0;
    unsigned int classCount = 0;
    Class *classes = objc_copyClassList(&classCount);
    if (!classes) return 0;

    for (unsigned int i = 0; i < classCount; i++) {
        Class cls = classes[i];
        const char *img = class_getImageName(cls);
        if (!VSIsAppImage(img)) continue;
        total++;
        hits += VSScanMethodList(cls, NO, verbose);
        hits += VSScanMethodList(object_getClass(cls), YES, verbose);
    }
    free(classes);

    VSLog(@"scan: %d class trong app, hook thêm %d method", total, hits);
    return hits;
}

#pragma mark - NSUserDefaults hooks

static BOOL (*gOrigBoolForKey)(id, SEL, NSString *) = NULL;
static NSInteger (*gOrigIntegerForKey)(id, SEL, NSString *) = NULL;

static BOOL VSKeyLooksPro(NSString *key) {
    if (![key isKindOfClass:[NSString class]]) return NO;
    NSString *k = key.lowercaseString;
    NSArray *bad = @[@"prompt", @"process", @"profile", @"property", @"protect",
                     @"problem", @"progress", @"private", @"product", @"prod"];
    for (NSString *b in bad) if ([k containsString:b]) return NO;

    NSArray *good = @[@"pro", @"premium", @"purchase", @"unlock", @"multilayer",
                      @"multi_layer", @"subscri", @"vip", @"license", @"entitle", @"paid"];
    for (NSString *g in good) if ([k containsString:g]) return YES;
    return NO;
}

static BOOL VSKeyLooksLayerLimit(NSString *key) {
    if (![key isKindOfClass:[NSString class]]) return NO;
    NSString *k = key.lowercaseString;
    return ([k containsString:@"layer"] &&
            ([k containsString:@"max"] || [k containsString:@"limit"] || [k containsString:@"cap"]));
}

static BOOL VSHookBoolForKey(id self, SEL _cmd, NSString *key) {
    if (VSKeyLooksPro(key)) {
        VSLog(@"NSUserDefaults boolForKey:%@ -> YES", key);
        return YES;
    }
    return gOrigBoolForKey ? gOrigBoolForKey(self, _cmd, key) : NO;
}

static NSInteger VSHookIntegerForKey(id self, SEL _cmd, NSString *key) {
    if (VSKeyLooksLayerLimit(key)) {
        VSLog(@"NSUserDefaults integerForKey:%@ -> 40", key);
        return 40;
    }
    return gOrigIntegerForKey ? gOrigIntegerForKey(self, _cmd, key) : 0;
}

static void VSHookUserDefaults(void) {
    Class cls = [NSUserDefaults class];

    Method m1 = class_getInstanceMethod(cls, @selector(boolForKey:));
    if (m1) {
        gOrigBoolForKey = (BOOL (*)(id, SEL, NSString *))method_setImplementation(m1, (IMP)VSHookBoolForKey);
    }

    Method m2 = class_getInstanceMethod(cls, @selector(integerForKey:));
    if (m2) {
        gOrigIntegerForKey = (NSInteger (*)(id, SEL, NSString *))method_setImplementation(m2, (IMP)VSHookIntegerForKey);
    }
}

#pragma mark - StoreKit hooks

static NSInteger (*gOrigTxnState)(id, SEL) = NULL;

static NSInteger VSHookTxnState(id self, SEL _cmd) {
    return 1; // SKPaymentTransactionStatePurchased
}

static void VSHookStoreKit(void) {
    Class cls = NSClassFromString(@"SKPaymentTransaction");
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, @selector(transactionState));
    if (m) {
        gOrigTxnState = (NSInteger (*)(id, SEL))method_setImplementation(m, (IMP)VSHookTxnState);
        VSLog(@"hook SKPaymentTransaction transactionState -> Purchased");
    }
}

#pragma mark - Install

static void VSInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!gHookedKeys) gHookedKeys = [NSMutableSet set];

        VSLog(@"VSUnlock40 loaded – bundle=%@", [NSBundle mainBundle].bundleIdentifier);

        VSHookUserDefaults();
        VSHookStoreKit();

        // Quét ngay (class đã load sẵn sau dyld)
        VSScanAppClasses(NO);

        // Quét lại vài lần sau khi UI / thư viện phụ được load
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                VSScanAppClasses(YES);
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                VSScanAppClasses(NO);
            });
        }];
    });
}

__attribute__((constructor))
static void VSUnlock40Init(void) {
    @autoreleasepool {
        VSInstall();
    }
}
