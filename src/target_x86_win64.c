/* Compiles libffi's libffi/src/x86/ffiw64.c on its target only, so that one OBJECTS list
   serves every platform without make conditionals. */
#if defined(__x86_64__)
#include "libffi/src/x86/ffiw64.c"
#else
typedef int zuffispike_empty_translation_unit;
#endif
