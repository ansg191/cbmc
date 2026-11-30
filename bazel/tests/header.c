// Uses the CPROVER primitives through <cprover.h>, so that this file is
// accepted both by CBMC and by an ordinary C or C++ compiler.

#include <cprover.h>

int nondet_int(void);

int checked_increment(int x)
  __CPROVER_requires(x < 100)
  __CPROVER_ensures(__CPROVER_return_value == x + 1)
{
  return x + 1;
}

int main(void)
{
  int x = nondet_int();
  __CPROVER_assume(x > 0 && x < 100);
  __CPROVER_assert(x != 0, "holds: x is positive");
  __CPROVER_assert(checked_increment(x) != 43, "fails: x may be 42");
  return 0;
}
