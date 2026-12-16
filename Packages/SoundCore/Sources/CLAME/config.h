/* Minimal LAME build configuration for Apple platforms (arm64 and x86_64). */
#define HAVE_STDINT_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_LIMITS_H 1
#define HAVE_ERRNO_H 1
#define HAVE_FCNTL_H 1
#define STDC_HEADERS 1
#define TAKEHIRO_IEEE754_HACK 1
#define USE_FAST_LOG 1
#define ieee754_float32_t float
#define PACKAGE "lame"
#define VERSION "3.100"

/* SwiftPM defines DEBUG in debug builds; LAME then prints bitstream traces to stderr. */
#undef DEBUG
