// Checks that <cprover.h> is valid C++.

#include <cprover.h>

int nondet_int();

int use_primitives()
{
  int x = nondet_int();
  __CPROVER_assume(x > 0);
  __CPROVER_assert(x != 0, "x is positive");
  __CPROVER_assert(__CPROVER_r_ok(&x, sizeof(x)), "x is readable");
  __CPROVER_assert(!__CPROVER_overflow_mult(x, 2), "no overflow");
  return x;
}
