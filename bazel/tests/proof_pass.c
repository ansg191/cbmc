// Verified by a cbmc_test that depends on //:cprover_header and on a library
// providing proof_limits.h and a preprocessor definition.

#include <cprover.h>

#include "proof_limits.h"

#ifndef PROOF_FROM_DEFINES
#error "the defines attribute was not applied"
#endif

// cbmc_test must define __CPROVER__ when preprocessing for CBMC. This is
// checked by an assertion rather than #error, because the file is also
// compiled by the ordinary compiler, which does not define it.
#ifdef __CPROVER__
#define PREPROCESSED_FOR_CBMC 1
#else
#define PREPROCESSED_FOR_CBMC 0
#endif

int nondet_int(void);

int main(void)
{
  int x = nondet_int();
  __CPROVER_assume(x > 0 && x < PROOF_LIMIT);
  __CPROVER_assert(x + 1 <= PROOF_LIMIT, "x stays within the limit");
  __CPROVER_assert(PREPROCESSED_FOR_CBMC, "preprocessed with __CPROVER__");
  return 0;
}
