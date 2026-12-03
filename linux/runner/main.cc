#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <string>

#include "my_application.h"

namespace {

constexpr char kLibraryPathMarker[] = "CAPTIONCRAFT_BUNDLE_LIBS";

// The FFmpeg plugin opens libffmpegkit.so by bare name, and FFmpeg then loads
// its codec libraries the same way. glibc resolves those from the calling
// library's RUNPATH or LD_LIBRARY_PATH, never from this executable's
// $ORIGIN/lib, so without this the bundled FFmpeg is never found and every
// export fails. Re-executing once with the bundle's lib directory on
// LD_LIBRARY_PATH makes the whole bundle self-contained.
void EnsureBundledLibrariesResolve(char** argv) {
  if (getenv(kLibraryPathMarker) != nullptr) return;
  char executable[PATH_MAX];
  const ssize_t length =
      readlink("/proc/self/exe", executable, sizeof(executable) - 1);
  if (length <= 0) return;
  executable[length] = '\0';
  std::string library_dir(executable);
  const size_t slash = library_dir.rfind('/');
  if (slash == std::string::npos) return;
  library_dir.resize(slash);
  library_dir += "/lib";

  std::string library_path = library_dir;
  const char* existing = getenv("LD_LIBRARY_PATH");
  if (existing != nullptr && existing[0] != '\0') {
    library_path += ":";
    library_path += existing;
  }
  setenv("LD_LIBRARY_PATH", library_path.c_str(), 1);
  setenv(kLibraryPathMarker, library_dir.c_str(), 1);
  execv(executable, argv);
  // execv only returns on failure: carry on without FFmpeg rather than not
  // starting at all.
}

}  // namespace

int main(int argc, char** argv) {
  EnsureBundledLibrariesResolve(argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
