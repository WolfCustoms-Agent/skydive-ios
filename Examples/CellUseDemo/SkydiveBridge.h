#import "SkydiveAudio.h"
#include <stdbool.h>
#include <stdint.h>

// Only the active paired session resolves display names to installed apps.
uint64_t skydive_launch_begin(uint32_t target);
uint64_t skydive_launch_named(const char *display_name);
int32_t skydive_launch_poll(uint64_t request, bool clear);
bool skydive_launch_available(void);
int32_t skydive_launch_ms(uint64_t request, bool service);
