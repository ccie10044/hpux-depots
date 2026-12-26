/*
 * recipes/libtool/probe.c: what this host has for loading a library at run
 * time, asked before configure is. libltdl is built from the answers of
 * configure (ltdl.m4, LT_LIB_DLLOAD: AC_SEARCH_LIBS([dlopen], [dl]),
 * AC_CHECK_FUNC([shl_load]), AC_CHECK_LIB([dld], [shl_load])), and
 * recipes/libtool/build.sh compares those answers with these.
 *
 * Two ways to compile it.
 *
 * 1. cc -DPROBE_FUNC=<name> probe.c [-ldld]
 *    A link test for one function, the way AC_CHECK_FUNC writes it: the
 *    function is declared with a made-up type and called, no header is
 *    read, and the program is never run. The recipe links it for shl_load,
 *    shl_findsym, shl_unload, dlopen, dlsym, dlclose and dlerror, once
 *    with no library and once with -ldld, and writes down which links
 *    end with status 0.
 *
 * 2. cc [-DHAVE_SHL] [-DHAVE_DL] probe.c [-ldld]
 *    The program. It prints what <dl.h> and <dlfcn.h> define, and then
 *    loads the library named by its first argument, a file the recipe has
 *    just made in its scratch directory with "gcc -fPIC -shared", looks
 *    up the function probe_answer in it, calls it (the answer is 42) and
 *    unloads the library: once with shl_load, shl_findsym and shl_unload
 *    (the calls of libltdl's loaders/shl_load.c, with the flags it uses)
 *    and once with dlopen, dlsym and dlclose (loaders/dlopen.c). Each
 *    family is compiled in only when the recipe found that it links.
 *
 * Every line it prints is "name=value" or begins with "info". The last
 * line is "probe=done"; a run that does not reach it has crashed.
 */
#ifdef PROBE_FUNC

char PROBE_FUNC ();
int
main ()
{
  return PROBE_FUNC () ? 0 : 0;
}

#else

#include <stdio.h>
#include <string.h>
#include <errno.h>
#ifdef HAVE_SHL
#include <dl.h>
#endif
#ifdef HAVE_DL
#include <dlfcn.h>
#endif

typedef int (*answer_fn) (void);

#define SHOW(name) printf ("info %s=%ld\n", #name, (long) (name))
#define MISSING(name) printf ("info %s is not defined\n", name)

int
main (int argc, char **argv)
{
  const char *lib;

  if (argc != 2)
    {
      fprintf (stderr, "usage: probe <shared library>\n");
      return 2;
    }
  lib = argv[1];

#ifdef HAVE_SHL
  /* The names of libltdl/loaders/shl_load.c. It defines DYNAMIC_PATH and
     BIND_RESTRICTED as 0 when the header does not have them. */
#ifdef BIND_IMMEDIATE
  SHOW (BIND_IMMEDIATE);
#else
  MISSING ("BIND_IMMEDIATE");
#endif
#ifdef BIND_DEFERRED
  SHOW (BIND_DEFERRED);
#else
  MISSING ("BIND_DEFERRED");
#endif
#ifdef BIND_NONFATAL
  SHOW (BIND_NONFATAL);
#else
  MISSING ("BIND_NONFATAL");
#endif
#ifdef BIND_RESTRICTED
  SHOW (BIND_RESTRICTED);
#else
  MISSING ("BIND_RESTRICTED");
#endif
#ifdef DYNAMIC_PATH
  SHOW (DYNAMIC_PATH);
#else
  MISSING ("DYNAMIC_PATH");
#endif
#ifdef TYPE_UNDEFINED
  SHOW (TYPE_UNDEFINED);
#else
  MISSING ("TYPE_UNDEFINED");
#endif
#else
  printf ("info dl.h was not read: shl_load did not link\n");
#endif

#ifdef HAVE_DL
  /* The names of libltdl/loaders/dlopen.c. */
#ifdef RTLD_LAZY
  SHOW (RTLD_LAZY);
#else
  MISSING ("RTLD_LAZY");
#endif
#ifdef RTLD_NOW
  SHOW (RTLD_NOW);
#else
  MISSING ("RTLD_NOW");
#endif
#ifdef RTLD_GLOBAL
  SHOW (RTLD_GLOBAL);
#else
  MISSING ("RTLD_GLOBAL");
#endif
#ifdef RTLD_LOCAL
  SHOW (RTLD_LOCAL);
#else
  MISSING ("RTLD_LOCAL");
#endif
#else
  printf ("info dlfcn.h was not read: dlopen did not link\n");
#endif

#ifdef HAVE_SHL
  {
    int flags = 0;
    shl_t h;
    void *addr = 0;

#ifdef BIND_IMMEDIATE
    flags |= BIND_IMMEDIATE;
#endif
#ifdef BIND_NONFATAL
    flags |= BIND_NONFATAL;
#endif
#ifdef DYNAMIC_PATH
    flags |= DYNAMIC_PATH;
#endif
    errno = 0;
    h = shl_load (lib, flags, 0L);
    if (!h)
      printf ("shl_load=fails\ninfo shl_load: errno %d (%s)\n", errno,
              strerror (errno));
    else
      {
        errno = 0;
        if (shl_findsym (&h, "probe_answer", TYPE_UNDEFINED, &addr) != 0
            || !addr)
          printf ("shl_load=loads\nshl_findsym=fails\ninfo shl_findsym: errno %d (%s)\n",
                  errno, strerror (errno));
        else
          {
            printf ("shl_load=works\n");
            printf ("shl_answer=%d\n", ((answer_fn) addr) ());
          }
        errno = 0;
        if (shl_unload (h) != 0)
          printf ("shl_unload=fails\ninfo shl_unload: errno %d (%s)\n", errno,
                  strerror (errno));
        else
          printf ("shl_unload=works\n");
      }
    fflush (stdout);
  }
#else
  printf ("shl_load=absent\n");
#endif

#ifdef HAVE_DL
  {
    void *d;
    void *addr;
    const char *e;

    d = dlopen (lib, RTLD_NOW);
    if (!d)
      {
        e = dlerror ();
        printf ("dlopen=fails\ninfo dlopen: %s\n", e ? e : "(dlerror has no text)");
      }
    else
      {
        addr = dlsym (d, "probe_answer");
        if (!addr)
          {
            e = dlerror ();
            printf ("dlopen=loads\ndlsym=fails\ninfo dlsym: %s\n",
                    e ? e : "(dlerror has no text)");
          }
        else
          {
            printf ("dlopen=works\n");
            printf ("dl_answer=%d\n", ((answer_fn) addr) ());
          }
        if (dlclose (d) != 0)
          {
            e = dlerror ();
            printf ("dlclose=fails\ninfo dlclose: %s\n",
                    e ? e : "(dlerror has no text)");
          }
        else
          printf ("dlclose=works\n");
      }
    fflush (stdout);
    /* What dlerror says for a file that is not there: libltdl hands that
       text to its caller. */
    d = dlopen ("/build/tmp/no-such-directory-of-the-probe/none.sl", RTLD_NOW);
    if (d)
      {
        printf ("info dlopen of a missing file returned a handle\n");
        dlclose (d);
      }
    else
      {
        e = dlerror ();
        printf ("info dlerror for a missing file: %s\n",
                e ? e : "(dlerror has no text)");
      }
  }
#else
  printf ("dlopen=absent\n");
#endif

  printf ("probe=done\n");
  return 0;
}

#endif
