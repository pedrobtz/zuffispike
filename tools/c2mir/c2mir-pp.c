/* c2mir-pp: upstream c2mir in preprocess-only mode (spike question 4).
 *
 * Usage: c2mir-pp [-I dir]... [-D name[=value]]... [-U name]... file
 *
 * Writes the preprocessed text of `file` to stdout and c2mir's diagnostics
 * to stderr; exits 0 on success, 1 if c2mir reports an error. This is what
 * the c2mir driver's -E does, without the code generator and interpreter
 * the driver links, so only mir.c and c2mir.c are compiled. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "mir.h"
#include "c2mir/c2mir.h"

typedef struct {
  unsigned char *buf;
  size_t len, pos;
} input_t;

static int input_getc (void *data) {
  input_t *in = data;
  return in->pos >= in->len ? EOF : in->buf[in->pos++];
}

static int read_file (const char *name, input_t *in) {
  FILE *f = fopen (name, "rb");
  size_t cap = 1 << 16, n;
  if (f == NULL) return 0;
  in->buf = malloc (cap);
  in->len = in->pos = 0;
  while ((n = fread (in->buf + in->len, 1, cap - in->len, f)) > 0) {
    in->len += n;
    if (in->len == cap) in->buf = realloc (in->buf, cap *= 2);
  }
  fclose (f);
  return 1;
}

int main (int argc, char **argv) {
  struct c2mir_options opts;
  const char **dirs = calloc ((size_t) argc, sizeof (char *));
  struct c2mir_macro_command *macros = calloc ((size_t) argc, sizeof (*macros));
  const char *file = NULL;
  size_t ndirs = 0, nmacros = 0;
  input_t in;
  MIR_context_t ctx;
  int ok;

  for (int i = 1; i < argc; i++) {
    const char *a = argv[i];
    if ((a[0] == '-') && (a[1] == 'I' || a[1] == 'D' || a[1] == 'U')) {
      const char *v = a[2] != '\0' ? a + 2 : (i + 1 < argc ? argv[++i] : "");
      if (a[1] == 'I') {
        dirs[ndirs++] = v;
      } else {
        char *name = malloc (strlen (v) + 1), *eq;
        strcpy (name, v);
        macros[nmacros].def_p = a[1] == 'D';
        macros[nmacros].def = "1";
        if (a[1] == 'D' && (eq = strchr (name, '=')) != NULL) {
          *eq = '\0';
          macros[nmacros].def = eq + 1;
        }
        macros[nmacros++].name = name;
      }
    } else {
      file = a;
    }
  }
  if (file == NULL || !read_file (file, &in)) {
    fprintf (stderr, "c2mir-pp: cannot read %s\n", file == NULL ? "(no file)" : file);
    return 2;
  }
  memset (&opts, 0, sizeof (opts));
  opts.message_file = stderr;
  opts.prepro_only_p = 1;
  opts.prepro_output_file = stdout;
  opts.include_dirs_num = ndirs;
  opts.include_dirs = dirs;
  opts.macro_commands_num = nmacros;
  opts.macro_commands = macros;
  ctx = MIR_init ();
  c2mir_init (ctx);
  ok = c2mir_compile (ctx, &opts, input_getc, &in, file, NULL);
  c2mir_finish (ctx);
  MIR_finish (ctx);
  fflush (stdout);
  return ok ? 0 : 1;
}
