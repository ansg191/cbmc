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

  // Primitives that CBMC's type checker handles itself, which <cprover.h>
  // has to declare by hand.
  __CPROVER_assert(__CPROVER_r_ok(&x, sizeof(x)), "x is readable");
  __CPROVER_assert(__CPROVER_w_ok(&x), "x is writeable");
  __CPROVER_assert(!__CPROVER_overflow_plus(x, 1), "x + 1 does not overflow");
  __CPROVER_assert(__CPROVER_saturating_plus(x, 1) == x + 1, "no saturation");
  return 0;
}
