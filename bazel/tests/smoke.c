int nondet_int(void);

int main(void)
{
  int x = nondet_int();
  __CPROVER_assume(x > 0 && x < 100);
  __CPROVER_assert(x != 0, "holds: x is positive");
  __CPROVER_assert(x != 42, "fails: x may be 42");
  return 0;
}
