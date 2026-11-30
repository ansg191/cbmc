// Smoke test for the C++ API: verifies the program given as first argument
// and expects verification to fail.

#include <libcprover-cpp/api.h>
#include <libcprover-cpp/api_options.h>
#include <libcprover-cpp/verification_result.h>

#include <iostream>

int main(int argc, char *argv[])
{
  if(argc != 2)
  {
    std::cerr << "usage: api_smoke_test <program.c>\n";
    return 2;
  }

  api_sessiont session{api_optionst::create()};
  std::cout << "API version: " << *session.get_api_version() << '\n';

  session.load_model_from_files({argv[1]});
  const auto result = session.verify_model();

  if(result->final_result() != verifier_resultt::FAIL)
  {
    std::cerr << "expected verification to fail\n";
    return 1;
  }

  return 0;
}
