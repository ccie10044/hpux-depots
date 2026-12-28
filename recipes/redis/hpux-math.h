/* What the headers of HP-UX 11.11 do not declare; see hpux-math.c. */
#ifndef __cplusplus
float roundf(float);
long double ceill(long double);
long long llroundl(long double);
#endif
#define llabs __builtin_llabs
