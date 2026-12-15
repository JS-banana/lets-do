#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>
#import <unistd.h>

// Only Sparkle decides whether an update is eligible. The app can bring the
// pending alert to the front with the same command as a manual check.
@interface UpdateReminders : NSObject <SPUStandardUserDriverDelegate>
@property (nonatomic) BOOL pendingCheck;
- (void)requestCheck:(SPUUpdater *)updater;
@end

@implementation UpdateReminders
- (void)requestCheck:(SPUUpdater *)updater {
    // A click can cross the busy notification on the two pipes. Keep one
    // request until Sparkle can start a check or focus its pending alert.
    self.pendingCheck = !updater.canCheckForUpdates;
    if (self.pendingCheck) return;
    [NSApp activateIgnoringOtherApps:YES];
    [updater checkForUpdates];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    if (![keyPath isEqualToString:NSStringFromSelector(@selector(canCheckForUpdates))]) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    SPUUpdater *updater = object;
    write(STDOUT_FILENO, updater.canCheckForUpdates ? "R" : "B", 1);
    if (updater.canCheckForUpdates && self.pendingCheck) {
        // Finish the current driver transition before calling back into Sparkle.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.pendingCheck) [self requestCheck:updater];
        });
    }
}

- (BOOL)supportsGentleScheduledUpdateReminders { return YES; }

- (BOOL)standardUserDriverShouldHandleShowingScheduledUpdate:(SUAppcastItem *)update
                                         andInImmediateFocus:(BOOL)immediateFocus {
    return update.isCriticalUpdate;
}

- (void)standardUserDriverWillHandleShowingUpdate:(BOOL)handled forUpdate:(SUAppcastItem *)update
                                           state:(SPUUserUpdateState *)state {
    if (!handled) write(STDOUT_FILENO, "A", 1);
}

- (void)standardUserDriverWillFinishUpdateSession {
    write(STDOUT_FILENO, "D", 1);
}
@end

// The host owns stdin. EOF ends the helper when the app quits, including during installation.
int main(void) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSURL *hostURL = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent
            .URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
        NSBundle *host = [NSBundle bundleWithURL:hostURL];
        if (host.bundleIdentifier == nil ||
            ![[host.bundleIdentifier stringByAppendingString:@".updater"]
                isEqualToString:NSBundle.mainBundle.bundleIdentifier]) return 1;

        UpdateReminders *reminders = [UpdateReminders new];
        SPUStandardUserDriver *driver = [[SPUStandardUserDriver alloc] initWithHostBundle:host delegate:reminders];
        SPUUpdater *updater = [[SPUUpdater alloc] initWithHostBundle:host applicationBundle:host
                                                         userDriver:driver delegate:nil];
        NSError *error = nil;
        if (![updater startUpdater:&error]) {
            NSLog(@"Cannot start software updates: %@", error.localizedDescription);
            return 1;
        }
        NSString *availability = NSStringFromSelector(@selector(canCheckForUpdates));
        [updater addObserver:reminders forKeyPath:availability options:NSKeyValueObservingOptionInitial context:NULL];
        dispatch_source_t commands = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0,
                                                            dispatch_get_main_queue());
        dispatch_source_set_event_handler(commands, ^{
            char bytes[32];
            ssize_t count = read(STDIN_FILENO, bytes, sizeof(bytes));
            if (count < 0 && errno == EINTR) return;
            if (count <= 0) {
                [application terminate:nil];
                return;
            }
            for (ssize_t index = 0; index < count; index++) {
                switch (bytes[index]) {
                    case 'C': [reminders requestCheck:updater]; break;
                    case 'Y': updater.automaticallyChecksForUpdates = YES; break;
                    case 'N': updater.automaticallyChecksForUpdates = NO; break;
                }
            }
        });
        dispatch_resume(commands);
        [application run];
        dispatch_source_cancel(commands);
        [updater removeObserver:reminders forKeyPath:availability];
    }
    return 0;
}
