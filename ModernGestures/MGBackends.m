// Gestes modernes 2 — system settings behind the Control Center buttons.
// Every class is looked up at run time; a missing one only disables its button.
#import "MG.h"
#include <dlfcn.h>

@interface RadiosPreferences : NSObject
- (BOOL)airplaneMode;
- (void)setAirplaneMode:(BOOL)on;
@end
@interface SBWiFiManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)wiFiEnabled;
- (void)setWiFiEnabled:(BOOL)on;
@end
@interface BluetoothManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)enabled;
- (BOOL)setEnabled:(BOOL)on;
- (BOOL)setPowered:(BOOL)on;
@end
@interface SBOrientationLockManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUserLocked;
- (void)lock;
- (void)unlock;
@end
@interface _CDBatterySaver : NSObject
+ (instancetype)batterySaver;
- (long long)getPowerMode;
- (BOOL)setPowerMode:(long long)mode error:(id *)err;
@end
@interface BBSettingsGateway : NSObject
- (void)setBehaviorOverrideStatus:(long long)status;
- (void)setBehaviorOverrideStatusChangeHandler:(id)handler;
@end
@interface AVFlashlight : NSObject
+ (BOOL)hasFlashlight;
- (float)flashlightLevel;
- (BOOL)setFlashlightLevel:(float)level withError:(id *)err;
- (void)turnPowerOff;
@end
@interface CBBlueLightClient : NSObject
- (BOOL)getBlueLightStatus:(void *)status;
- (BOOL)setEnabled:(BOOL)on;
@end
@interface SBBrightnessController : NSObject
+ (instancetype)sharedBrightnessController;
- (void)_setBrightnessLevel:(float)level showHUD:(BOOL)hud;
- (void)setBrightnessLevel:(float)level;
@end
@interface AVSystemController : NSObject
+ (instancetype)sharedAVSystemController;
- (BOOL)getActiveCategoryVolume:(float *)v andName:(NSString **)name;
- (BOOL)setActiveCategoryVolumeTo:(float)v;
@end
@interface UIApplication (MGLaunch)
- (BOOL)launchApplicationWithIdentifier:(NSString *)i suspended:(BOOL)s;
@end

static RadiosPreferences *sRadios;
static BBSettingsGateway *sDNDGateway;
static AVFlashlight *sFlashlight;
static CBBlueLightClient *sBlueLight;
static BOOL sDNDOn, sFlashOn;
static Boolean (*sCellGet)(void);
static void (*sCellSet)(Boolean);
static void (*sMRSend)(int, NSDictionary *);
static void (*sMRInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
static void (*sMRPlaying)(dispatch_queue_t, void (^)(Boolean));

typedef struct { BOOL active; BOOL enabled; BOOL sunSchedulePermitted; int mode;
                 int s1, s2, s3, s4; unsigned long long disableFlags; char pad[16]; } MGBlueLightStatus;

static Class C(NSString *n) { return NSClassFromString(n); }
static void Load(const char *path) { dlopen(path, RTLD_LAZY); }

void MGBackendsInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Load("/System/Library/PrivateFrameworks/AppSupport.framework/AppSupport");
        Load("/System/Library/PrivateFrameworks/BluetoothManager.framework/BluetoothManager");
        Load("/System/Library/PrivateFrameworks/CoreDuet.framework/CoreDuet");
        Load("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness");
        Load("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard");
        Load("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote");
        Load("/System/Library/Frameworks/AVFoundation.framework/AVFoundation");
        Load("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony");
        @try {
            sRadios = [[C(@"RadiosPreferences") alloc] init];
            sBlueLight = [[C(@"CBBlueLightClient") alloc] init];
            if ([C(@"AVFlashlight") hasFlashlight]) sFlashlight = [[C(@"AVFlashlight") alloc] init];
            sDNDGateway = [[C(@"BBSettingsGateway") alloc] init];
            if ([sDNDGateway respondsToSelector:@selector(setBehaviorOverrideStatusChangeHandler:)]) {
                [sDNDGateway setBehaviorOverrideStatusChangeHandler:^(long long status) { sDNDOn = status > 0; }];
            }
            (void)[C(@"BluetoothManager") sharedInstance];      // starts its connection early
        } @catch (NSException *e) { MGLog(@"backend init: %@", e.reason); }
        sCellGet = (Boolean (*)(void))dlsym(RTLD_DEFAULT, "CTCellularDataPlanGetIsEnabled");
        sCellSet = (void (*)(Boolean))dlsym(RTLD_DEFAULT, "CTCellularDataPlanSetIsEnabled");
        sMRSend = (void (*)(int, NSDictionary *))dlsym(RTLD_DEFAULT, "MRMediaRemoteSendCommand");
        sMRInfo = (void (*)(dispatch_queue_t, void (^)(CFDictionaryRef)))dlsym(RTLD_DEFAULT, "MRMediaRemoteGetNowPlayingInfo");
        sMRPlaying = (void (*)(dispatch_queue_t, void (^)(Boolean)))dlsym(RTLD_DEFAULT, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        // DND state from the status bar file written by SpringBoard is not public; keep the last known one
        sDNDOn = [[NSUserDefaults standardUserDefaults] boolForKey:@"MGDNDLast"];
    });
}

BOOL MGToggleGet(MGToggle t) {
    MGBackendsInit();
    @try {
        switch (t) {
            case MGToggleAirplane: return [sRadios respondsToSelector:@selector(airplaneMode)] && [sRadios airplaneMode];
            case MGToggleCellular: return sCellGet ? sCellGet() : NO;
            case MGToggleWiFi: { SBWiFiManager *m = [C(@"SBWiFiManager") sharedInstance]; return [m respondsToSelector:@selector(wiFiEnabled)] && [m wiFiEnabled]; }
            case MGToggleBluetooth: { BluetoothManager *m = [C(@"BluetoothManager") sharedInstance]; return [m respondsToSelector:@selector(enabled)] && [m enabled]; }
            case MGToggleRotationLock: { SBOrientationLockManager *m = [C(@"SBOrientationLockManager") sharedInstance]; return [m respondsToSelector:@selector(isUserLocked)] && [m isUserLocked]; }
            case MGToggleLowPower: { _CDBatterySaver *m = [C(@"_CDBatterySaver") batterySaver]; return [m respondsToSelector:@selector(getPowerMode)] && [m getPowerMode] == 1; }
            case MGToggleDND: return sDNDOn;
            case MGToggleFlashlight: return [sFlashlight respondsToSelector:@selector(flashlightLevel)] ? [sFlashlight flashlightLevel] > 0.01f : sFlashOn;
            case MGToggleNightShift: {
                MGBlueLightStatus st; memset(&st, 0, sizeof st);
                return [sBlueLight respondsToSelector:@selector(getBlueLightStatus:)] && [sBlueLight getBlueLightStatus:&st] && st.enabled;
            }
        }
    } @catch (NSException *e) { MGLog(@"get %ld: %@", (long)t, e.reason); }
    return NO;
}

void MGToggleSet(MGToggle t, BOOL on) {
    MGBackendsInit();
    @try {
        switch (t) {
            case MGToggleAirplane: [sRadios setAirplaneMode:on]; break;
            case MGToggleCellular: if (sCellSet) sCellSet(on); break;
            case MGToggleWiFi: [(SBWiFiManager *)[C(@"SBWiFiManager") sharedInstance] setWiFiEnabled:on]; break;
            case MGToggleBluetooth: { BluetoothManager *m = [C(@"BluetoothManager") sharedInstance]; [m setPowered:on]; [m setEnabled:on]; break; }
            case MGToggleRotationLock: { SBOrientationLockManager *m = [C(@"SBOrientationLockManager") sharedInstance]; if (on) [m lock]; else [m unlock]; break; }
            case MGToggleLowPower: [(_CDBatterySaver *)[C(@"_CDBatterySaver") batterySaver] setPowerMode:(on ? 1 : 0) error:NULL]; break;
            case MGToggleDND:
                if ([sDNDGateway respondsToSelector:@selector(setBehaviorOverrideStatus:)]) [sDNDGateway setBehaviorOverrideStatus:(on ? 1 : 0)];
                sDNDOn = on;
                [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"MGDNDLast"];
                break;
            case MGToggleFlashlight:
                if (on) [sFlashlight setFlashlightLevel:1.0f withError:NULL]; else [sFlashlight turnPowerOff];
                sFlashOn = on;
                break;
            case MGToggleNightShift: [sBlueLight setEnabled:on]; break;
        }
    } @catch (NSException *e) { MGLog(@"set %ld: %@", (long)t, e.reason); }
}

float MGBrightnessGet(void) { return (float)[UIScreen mainScreen].brightness; }
void MGBrightnessSet(float v) {
    v = MAX(0.0f, MIN(1.0f, v));
    SBBrightnessController *b = [C(@"SBBrightnessController") sharedBrightnessController];
    if ([b respondsToSelector:@selector(_setBrightnessLevel:showHUD:)]) [b _setBrightnessLevel:v showHUD:NO];
    else if ([b respondsToSelector:@selector(setBrightnessLevel:)]) [b setBrightnessLevel:v];
    else [UIScreen mainScreen].brightness = v;
}

float MGVolumeGet(void) {
    AVSystemController *av = [C(@"AVSystemController") sharedAVSystemController];
    float v = 0; NSString *name = nil;
    if ([av respondsToSelector:@selector(getActiveCategoryVolume:andName:)]) [av getActiveCategoryVolume:&v andName:&name];
    return v;
}
void MGVolumeSet(float v) {
    AVSystemController *av = [C(@"AVSystemController") sharedAVSystemController];
    if ([av respondsToSelector:@selector(setActiveCategoryVolumeTo:)]) [av setActiveCategoryVolumeTo:MAX(0.0f, MIN(1.0f, v))];
}

void MGLaunch(NSString *bundleID) {
    UIApplication *sb = [UIApplication sharedApplication];
    if ([sb respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) [sb launchApplicationWithIdentifier:bundleID suspended:NO];
}

void MGMediaCommand(int command) { MGBackendsInit(); if (sMRSend) sMRSend(command, nil); }

void MGNowPlaying(void (^done)(NSString *, NSString *, UIImage *, BOOL)) {
    MGBackendsInit();
    if (!sMRInfo) { done(nil, nil, nil, NO); return; }
    sMRInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
        NSDictionary *d = (__bridge NSDictionary *)info;
        NSString *title = d[@"kMRMediaRemoteNowPlayingInfoTitle"];
        NSString *artist = d[@"kMRMediaRemoteNowPlayingInfoArtist"];
        NSData *art = d[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        UIImage *img = art.length ? [UIImage imageWithData:art] : nil;
        if (sMRPlaying) {
            sMRPlaying(dispatch_get_main_queue(), ^(Boolean playing) { done(title, artist, img, playing); });
        } else {
            done(title, artist, img, [d[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] floatValue] > 0);
        }
    });
}

int MGBatteryPercent(void) {
    UIDevice *d = [UIDevice currentDevice];
    d.batteryMonitoringEnabled = YES;
    float l = d.batteryLevel;
    return l < 0 ? -1 : (int)lroundf(l * 100);
}
