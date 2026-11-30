// Verified by a cbmc_test that depends on //:cprover_header and on a library
// providing proof_limits.h and a preprocessor definition.

#include <cprover.h>

#include "proof_limits.h"

#ifndef PROOF_FROM_DEFINES
#error "the defines attribute was not applied"
#endif

#ifndef __CPROVER__
#error "__CPROVER__ must be defined when preprocessing for CBMC"
#endif

int nondet_int(void);

int main(void)
{
  int x = nondet_int();
  __CPROVER_assume(x > 0 && x < PROOF_LIMIT);
  __CPROVER_assert(x + 1 <= PROOF_LIMIT, "x stays within the limit");
  return 0;
}
