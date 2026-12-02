/* Compiles libffi's libffi/src/x86/ffi64.c on its target only, so that one OBJECTS list
   serves every platform without make conditionals. */
#if defined(__x86_64__) && !defined(_WIN64)
#include "libffi/src/x86/ffi64.c"
#else
typedef int zuffispike_empty_translation_unit;
#endif
