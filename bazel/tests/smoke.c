// Given to cbmc and to the C++ API as is, without any include path, so this
// file cannot use <cprover.h>. The declarations below are only for ordinary
// compilers and IDEs.

#ifndef __CPROVER__
void __CPROVER_assume(_Bool assumption);
void __CPROVER_assert(_Bool assertion, const char *description);
#endif

int nondet_int(void);

int main(void)
{
  int x = nondet_int();
  __CPROVER_assume(x > 0 && x < 100);
  __CPROVER_assert(x != 0, "holds: x is positive");
  __CPROVER_assert(x != 42, "fails: x may be 42");
  return 0;
}
