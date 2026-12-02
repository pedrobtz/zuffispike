#ifndef ZUFFISPIKE_FIXTURE_H
#define ZUFFISPIKE_FIXTURE_H

double fx_twice(double x);
#ifdef __SIZEOF_INT128__
__int128 fx_i128(int a, __int128 b, double c, __int128 d);
#endif

#endif
