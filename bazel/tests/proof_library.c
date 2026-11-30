// Calls C library functions, for which CBMC has to use its own models. These
// are C sources that need preprocessing; cbmc_test has to have done that at
// build time. Without the models the calls return arbitrary values and both
// assertions fail.

#include <cprover.h>

#include <stdlib.h>
#include <string.h>

int main(void)
{
  char *buffer = malloc(4);
  if(!buffer)
    return 0;

  buffer[0] = 'a';
  buffer[1] = 'b';
  buffer[2] = 0;
  __CPROVER_assert(strlen(buffer) == 2, "strlen is modelled");

  char copy[4];
  memcpy(copy, buffer, 3);
  __CPROVER_assert(copy[1] == 'b', "memcpy is modelled");

  free(buffer);
  return 0;
}
