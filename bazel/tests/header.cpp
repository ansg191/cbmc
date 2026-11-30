// Checks that <cprover.h> is valid C++.

#include <cprover.h>

int nondet_int();

int use_primitives()
{
  int x = nondet_int();
  __CPROVER_assume(x > 0);
  __CPROVER_assert(x != 0, "x is positive");
  return x;
}
