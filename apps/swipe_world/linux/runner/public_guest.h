#ifndef SWIPEWORLD_PUBLIC_GUEST_H_
#define SWIPEWORLD_PUBLIC_GUEST_H_
#include <flutter_linux/flutter_linux.h>
// Registers only the finite, account-independent public website visitor API.
void register_public_guest(FlBinaryMessenger* messenger);
#endif
