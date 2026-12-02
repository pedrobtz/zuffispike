#ifndef ZUFFISPIKE_FIXTURE_H
#define ZUFFISPIKE_FIXTURE_H

double fx_twice(double x);
#ifdef __SIZEOF_INT128__
__extension__ typedef __int128 fx_int128;
__extension__ typedef unsigned __int128 fx_uint128;
fx_int128 fx_i128(int a, fx_int128 b, double c, fx_int128 d);
#endif

#endif
