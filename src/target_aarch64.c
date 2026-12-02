/* Compiles libffi's libffi/src/aarch64/ffi.c on its target only, so that one OBJECTS list
   serves every platform without make conditionals. */
#if defined(__aarch64__)
#include "libffi/src/aarch64/ffi.c"
#else
typedef int zuffispike_empty_translation_unit;
#endif
