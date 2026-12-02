/* Functions the spike calls through libffi. In their own translation unit,
   so that a direct call from spike.c is a real call, as it would be into
   another library. */
#include "fixture.h"

double fx_twice(double x) { return 2.0 * x; }

#ifdef __SIZEOF_INT128__
/* Integers in more than one register, around a double, so that a wrong
   placement of either 128-bit argument changes the result. */
__int128 fx_i128(int a, __int128 b, double c, __int128 d) {
  return b - d * 3 + a + (__int128)c;
}
#endif
