/*
 * Native POSIX stage-1 launcher for Bazel Python executables.
 *
 * Replaces rules_python's bash stage-1 script (`stage1_bootstrap_template.sh`)
 * while reusing `create_default_venv()` and `stage2_bootstrap_template.py`.
 * Per-target configuration is appended to a copy of this binary as a binary
 * trailer:
 *
 *   [compiled binary][NUL-delimited KEY=VALUE records][uint64_le len]["RPEXCFG1"]
 *
 * When the venv is built at build time (`RECREATE_VENV_AT_RUNTIME=0`), this
 * launcher discovers the runfiles root, sets `RUNFILES_DIR` and default
 * `PYTHONSAFEPATH=1`, and directly `execv`s the venv interpreter.
 *
 * When the venv must be materialized at runtime (`RECREATE_VENV_AT_RUNTIME=1`,
 * e.g. `--venvs_use_declare_symlink=no`), on Linux it snapshots the small set
 * of Bazel-managed files under `<venv_root>`, mounts a private in-memory tmpfs
 * over `<venv_root>` via `unshare(CLONE_NEWUSER | CLONE_NEWNS)`, replays the
 * snapshot with a real `bin/<python>` symlink, and `execv`s Python directly
 * (no parent wrapper process, no disk writes). If `RULES_PYTHON_EXTRACT_ROOT`
 * is set, or on macOS / `RULES_PYTHON_VENV_MOUNT=never` / `EPERM`, it falls
 * back to disk materialization.
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifdef __linux__
#include <sched.h>
#include <sys/mount.h>
#endif

#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

#ifndef PATH_MAX
#define PATH_MAX 4096
#endif

#define TRAILER_MAGIC "RPEXCFG1"
#define TRAILER_MAGIC_LEN 8
#define TRAILER_FOOTER_LEN 16
#define MAX_TRAILER_LEN (16U * 1024U * 1024U)
#define MAX_SYMLINK_HOPS 40

static bool g_verbose = false;

static void vlog(const char *fmt, const char *arg) {
  if (!g_verbose) return;
  fprintf(stderr, "native_launcher: ");
  fprintf(stderr, fmt, arg);
  fputc('\n', stderr);
}

static void *xmalloc(size_t n) {
  void *p = malloc(n ? n : 1);
  if (!p) {
    perror("native_launcher: malloc");
    _exit(127);
  }
  return p;
}

static void *xrealloc(void *ptr, size_t n) {
  void *p = realloc(ptr, n ? n : 1);
  if (!p) {
    perror("native_launcher: realloc");
    _exit(127);
  }
  return p;
}

static char *xstrdup(const char *s) {
  size_t n = strlen(s) + 1;
  char *p = xmalloc(n);
  memcpy(p, s, n);
  return p;
}

static bool copy_str(char *dst, size_t cap, const char *src) {
  size_t len = strlen(src);
  if (len >= cap) {
    errno = ENAMETOOLONG;
    return false;
  }
  memcpy(dst, src, len + 1);
  return true;
}

static bool path_join(char *dst, size_t cap, const char *a, const char *b) {
  size_t alen = strlen(a);
  size_t blen = strlen(b);
  while (alen > 1 && a[alen - 1] == '/') alen--;
  bool need_slash = (alen > 0 && a[alen - 1] != '/' && blen > 0 && b[0] != '/');
  size_t total = alen + (need_slash ? 1 : 0) + blen;
  if (total >= cap) {
    errno = ENAMETOOLONG;
    return false;
  }
  memcpy(dst, a, alen);
  size_t pos = alen;
  if (need_slash) dst[pos++] = '/';
  memcpy(dst + pos, b, blen);
  dst[pos + blen] = '\0';
  return true;
}

static bool path_append(char *dst, size_t cap, const char *base,
                        const char *suffix) {
  size_t blen = strlen(base);
  size_t slen = strlen(suffix);
  if (blen + slen >= cap) {
    errno = ENAMETOOLONG;
    return false;
  }
  memcpy(dst, base, blen);
  memcpy(dst + blen, suffix, slen + 1);
  return true;
}

static const char *path_basename(const char *path) {
  const char *slash = strrchr(path, '/');
  return slash ? slash + 1 : path;
}

static bool path_dirname(const char *path, char *out, size_t cap) {
  const char *slash = strrchr(path, '/');
  if (!slash) return copy_str(out, cap, ".");
  if (slash == path) return copy_str(out, cap, "/");
  size_t len = (size_t)(slash - path);
  if (len >= cap) {
    errno = ENAMETOOLONG;
    return false;
  }
  memcpy(out, path, len);
  out[len] = '\0';
  return true;
}

/* Lexically normalizes an absolute path (`.`, `..`, repeated `/`) without
 * following symlinks. */
static bool normalize_abs_path(const char *in, char *out, size_t out_cap) {
  const char *parts[512];
  size_t lens[512];
  size_t nparts = 0;

  const char *p = in;
  while (*p) {
    while (*p == '/') p++;
    if (!*p) break;
    const char *start = p;
    while (*p && *p != '/') p++;
    size_t len = (size_t)(p - start);
    if (len == 1 && start[0] == '.') continue;
    if (len == 2 && start[0] == '.' && start[1] == '.') {
      if (nparts > 0) nparts--;
      continue;
    }
    if (nparts >= 512) {
      errno = ENAMETOOLONG;
      return false;
    }
    parts[nparts] = start;
    lens[nparts] = len;
    nparts++;
  }

  if (nparts == 0) return copy_str(out, out_cap, "/");

  size_t pos = 0;
  for (size_t i = 0; i < nparts; i++) {
    if (pos + 1 + lens[i] + 1 > out_cap) {
      errno = ENAMETOOLONG;
      return false;
    }
    out[pos++] = '/';
    memcpy(out + pos, parts[i], lens[i]);
    pos += lens[i];
  }
  out[pos] = '\0';
  return true;
}

static bool normalize_to_abs(const char *path, char *out, size_t cap) {
  if (path[0] == '/') {
    return normalize_abs_path(path, out, cap);
  }
  char cwd[PATH_MAX];
  if (!getcwd(cwd, sizeof(cwd))) return false;
  char joined[PATH_MAX * 2];
  if (!path_join(joined, sizeof(joined), cwd, path)) return false;
  return normalize_abs_path(joined, out, cap);
}

static bool is_path_inside(const char *path, const char *root) {
  size_t rlen = strlen(root);
  if (strncmp(path, root, rlen) != 0) return false;
  return path[rlen] == '\0' || path[rlen] == '/';
}

static bool read_exact(int fd, void *buf, size_t len) {
  uint8_t *p = (uint8_t *)buf;
  size_t got = 0;
  while (got < len) {
    ssize_t r = read(fd, p + got, len - got);
    if (r < 0) {
      if (errno == EINTR) continue;
      return false;
    }
    if (r == 0) {
      errno = EIO;
      return false;
    }
    got += (size_t)r;
  }
  return true;
}

static char *read_file_all(const char *path, size_t *out_len) {
  int fd = open(path, O_RDONLY);
  if (fd < 0) return NULL;
  struct stat st;
  if (fstat(fd, &st) != 0) {
    close(fd);
    return NULL;
  }
  size_t cap = (st.st_size > 0) ? (size_t)st.st_size + 1 : 4096;
  char *buf = xmalloc(cap);
  size_t len = 0;
  for (;;) {
    if (len + 1 >= cap) {
      cap *= 2;
      buf = xrealloc(buf, cap);
    }
    ssize_t r = read(fd, buf + len, cap - len - 1);
    if (r < 0) {
      if (errno == EINTR) continue;
      free(buf);
      close(fd);
      return NULL;
    }
    if (r == 0) break;
    len += (size_t)r;
  }
  buf[len] = '\0';
  close(fd);
  if (out_len) *out_len = len;
  return buf;
}

static bool write_file_all(const char *path, const char *data, size_t len,
                           mode_t mode) {
  /* Unlink first so overwriting a read-only file in EXTRACT_ROOT succeeds. */
  (void)unlink(path);
  int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode);
  if (fd < 0) return false;
  size_t off = 0;
  while (off < len) {
    ssize_t w = write(fd, data + off, len - off);
    if (w < 0) {
      if (errno == EINTR) continue;
      close(fd);
      return false;
    }
    off += (size_t)w;
  }
  return close(fd) == 0;
}

static bool mkdir_p(const char *path) {
  char buf[PATH_MAX];
  if (!copy_str(buf, sizeof(buf), path)) return false;
  for (char *p = buf + 1; *p; p++) {
    if (*p == '/') {
      *p = '\0';
      if (mkdir(buf, 0755) != 0 && errno != EEXIST) return false;
      *p = '/';
    }
  }
  if (mkdir(buf, 0755) != 0 && errno != EEXIST) return false;
  return true;
}

static bool ensure_parent_dir(const char *path) {
  char parent[PATH_MAX];
  if (!path_dirname(path, parent, sizeof(parent))) return false;
  if (strcmp(parent, ".") == 0 || strcmp(parent, "/") == 0) return true;
  return mkdir_p(parent);
}

static void rm_rf(const char *path) {
  struct stat st;
  if (lstat(path, &st) != 0) return;
  if (!S_ISDIR(st.st_mode)) {
    (void)unlink(path);
    return;
  }
  DIR *d = opendir(path);
  if (!d) {
    (void)rmdir(path);
    return;
  }
  struct dirent *ent;
  char child[PATH_MAX];
  while ((ent = readdir(d)) != NULL) {
    if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
      continue;
    }
    if (path_join(child, sizeof(child), path, ent->d_name)) {
      rm_rf(child);
    }
  }
  closedir(d);
  (void)rmdir(path);
}

/* Trailer configuration parsed in place from a single heap buffer. */
typedef struct {
  char *buf;
  const char *stage2_bootstrap;
  const char *venv_root;
  const char *python_binary;
  const char *python_binary_actual;
  const char *venv_rel_site_packages;
  bool interpreter_is_runfile;
  bool recreate_venv_at_runtime;
  bool resolve_python_binary_at_runtime;
  const char **interpreter_args;
  size_t n_interpreter_args;
} LauncherConfig;

static bool get_self_exe_path(const char *argv0, char *out, size_t cap) {
#ifdef __linux__
  (void)argv0;
  ssize_t n = readlink("/proc/self/exe", out, cap - 1);
  if (n > 0 && (size_t)n < cap) {
    out[n] = '\0';
    return true;
  }
  return false;
#elif defined(__APPLE__)
  (void)argv0;
  uint32_t sz = (uint32_t)cap;
  if (_NSGetExecutablePath(out, &sz) == 0) {
    return true;
  }
  return false;
#else
  return argv0 && argv0[0] && normalize_to_abs(argv0, out, cap);
#endif
}

static int open_self_binary(const char *argv0) {
#ifdef __linux__
  int fd = open("/proc/self/exe", O_RDONLY);
  if (fd >= 0) return fd;
#endif
  char exe_path[PATH_MAX];
  if (get_self_exe_path(argv0, exe_path, sizeof(exe_path))) {
    int fd = open(exe_path, O_RDONLY);
    if (fd >= 0) return fd;
  }
  if (argv0 && argv0[0]) {
    return open(argv0, O_RDONLY);
  }
  errno = ENOENT;
  return -1;
}

static uint64_t read_u64_le(const uint8_t b[8]) {
  return ((uint64_t)b[0]) | ((uint64_t)b[1] << 8) | ((uint64_t)b[2] << 16) |
         ((uint64_t)b[3] << 24) | ((uint64_t)b[4] << 32) |
         ((uint64_t)b[5] << 40) | ((uint64_t)b[6] << 48) |
         ((uint64_t)b[7] << 56);
}

static bool load_trailer_config(const char *argv0, LauncherConfig *cfg) {
  memset(cfg, 0, sizeof(*cfg));
  int fd = open_self_binary(argv0);
  if (fd < 0) {
    perror("native_launcher: open self");
    return false;
  }

  off_t file_size = lseek(fd, 0, SEEK_END);
  if (file_size < TRAILER_FOOTER_LEN) {
    fprintf(stderr, "native_launcher: executable too small for config trailer\n");
    close(fd);
    return false;
  }

  uint8_t footer[TRAILER_FOOTER_LEN];
  if (lseek(fd, file_size - TRAILER_FOOTER_LEN, SEEK_SET) < 0 ||
      !read_exact(fd, footer, sizeof(footer))) {
    perror("native_launcher: read config footer");
    close(fd);
    return false;
  }

  if (memcmp(footer + 8, TRAILER_MAGIC, TRAILER_MAGIC_LEN) != 0) {
    fprintf(stderr, "native_launcher: missing config trailer magic\n");
    close(fd);
    return false;
  }

  uint64_t payload_len = read_u64_le(footer);
  if (payload_len == 0 || payload_len > MAX_TRAILER_LEN ||
      (uint64_t)file_size < payload_len + TRAILER_FOOTER_LEN) {
    fprintf(stderr, "native_launcher: invalid config trailer length\n");
    close(fd);
    return false;
  }

  cfg->buf = xmalloc((size_t)payload_len + 1);
  off_t payload_off = file_size - TRAILER_FOOTER_LEN - (off_t)payload_len;
  if (lseek(fd, payload_off, SEEK_SET) < 0 ||
      !read_exact(fd, cfg->buf, (size_t)payload_len)) {
    perror("native_launcher: read config payload");
    close(fd);
    return false;
  }
  cfg->buf[payload_len] = '\0';
  close(fd);

  size_t arg_cap = 0;
  size_t pos = 0;
  while (pos < (size_t)payload_len) {
    char *rec = cfg->buf + pos;
    size_t rec_len = strlen(rec);
    pos += rec_len + 1;
    if (rec_len == 0) continue;

    char *eq = strchr(rec, '=');
    if (!eq) continue;
    *eq = '\0';
    const char *key = rec;
    const char *val = eq + 1;

    if (strcmp(key, "STAGE2_BOOTSTRAP") == 0) {
      cfg->stage2_bootstrap = val;
    } else if (strcmp(key, "VENV_ROOT") == 0) {
      cfg->venv_root = val;
    } else if (strcmp(key, "PYTHON_BINARY") == 0) {
      cfg->python_binary = val;
    } else if (strcmp(key, "PYTHON_BINARY_ACTUAL") == 0) {
      cfg->python_binary_actual = val;
    } else if (strcmp(key, "VENV_REL_SITE_PACKAGES") == 0) {
      cfg->venv_rel_site_packages = val;
    } else if (strcmp(key, "INTERPRETER_IS_RUNFILE") == 0) {
      cfg->interpreter_is_runfile = (strcmp(val, "1") == 0);
    } else if (strcmp(key, "RECREATE_VENV_AT_RUNTIME") == 0) {
      cfg->recreate_venv_at_runtime = (strcmp(val, "1") == 0);
    } else if (strcmp(key, "RESOLVE_PYTHON_BINARY_AT_RUNTIME") == 0) {
      cfg->resolve_python_binary_at_runtime = (strcmp(val, "1") == 0);
    } else if (strcmp(key, "INTERPRETER_ARG") == 0) {
      if (cfg->n_interpreter_args == arg_cap) {
        arg_cap = arg_cap ? arg_cap * 2 : 8;
        cfg->interpreter_args =
            xrealloc(cfg->interpreter_args, arg_cap * sizeof(const char *));
      }
      cfg->interpreter_args[cfg->n_interpreter_args++] = val;
    }
  }

  if (!cfg->stage2_bootstrap || !cfg->stage2_bootstrap[0] || !cfg->venv_root ||
      !cfg->venv_root[0] || !cfg->python_binary_actual ||
      !cfg->python_binary_actual[0]) {
    fprintf(stderr, "native_launcher: incomplete config trailer\n");
    return false;
  }
  return true;
}

static bool is_valid_runfiles_root(const char *candidate,
                                   const char *stage2_rel) {
  if (!candidate || !candidate[0]) return false;
  char check[PATH_MAX];
  if (!path_join(check, sizeof(check), candidate, stage2_rel)) return false;
  return access(check, F_OK) == 0;
}

static bool search_path_executable(const char *name, char *out, size_t cap) {
  const char *path_env = getenv("PATH");
  if (!path_env || !path_env[0]) path_env = "/usr/bin:/bin";
  const char *p = path_env;
  while (*p) {
    const char *colon = strchr(p, ':');
    size_t dlen = colon ? (size_t)(colon - p) : strlen(p);
    char dir[PATH_MAX];
    if (dlen == 0) {
      copy_str(dir, sizeof(dir), ".");
    } else if (dlen < sizeof(dir)) {
      memcpy(dir, p, dlen);
      dir[dlen] = '\0';
    } else {
      dir[0] = '\0';
    }
    if (dir[0]) {
      char cand[PATH_MAX];
      if (path_join(cand, sizeof(cand), dir, name)) {
        struct stat st;
        if (stat(cand, &st) == 0 && S_ISREG(st.st_mode) &&
            access(cand, X_OK) == 0) {
          return normalize_to_abs(cand, out, cap);
        }
      }
    }
    if (!colon) break;
    p = colon + 1;
  }
  return false;
}

static bool probe_binary_path_for_runfiles(const char *start_path,
                                           const char *stage2_rel, char *out,
                                           size_t out_cap) {
  char cur[PATH_MAX];
  if (!normalize_to_abs(start_path, cur, sizeof(cur))) return false;

  for (int hop = 0; hop < MAX_SYMLINK_HOPS; hop++) {
    /* 1. `<cur>.runfiles` sibling directory. */
    char cand[PATH_MAX];
    if (path_append(cand, sizeof(cand), cur, ".runfiles") &&
        is_valid_runfiles_root(cand, stage2_rel)) {
      return copy_str(out, out_cap, cand);
    }

    /* 2. Last `*.runfiles/` ancestor embedded in `cur`. */
    const char *needle = ".runfiles/";
    const char *match = NULL;
    const char *scan = cur;
    while ((scan = strstr(scan, needle)) != NULL) {
      match = scan;
      scan += 1;
    }
    if (match) {
      size_t prefix_len = (size_t)(match - cur) + strlen(".runfiles");
      if (prefix_len < sizeof(cand)) {
        memcpy(cand, cur, prefix_len);
        cand[prefix_len] = '\0';
        if (is_valid_runfiles_root(cand, stage2_rel)) {
          return copy_str(out, out_cap, cand);
        }
      }
    }

    /* 3. Walk up parent directories (handles custom runfiles dir names). */
    char dir[PATH_MAX];
    if (path_dirname(cur, dir, sizeof(dir))) {
      for (;;) {
        if (is_valid_runfiles_root(dir, stage2_rel)) {
          return copy_str(out, out_cap, dir);
        }
        if (strcmp(dir, "/") == 0) break;
        char next_dir[PATH_MAX];
        if (!path_dirname(dir, next_dir, sizeof(next_dir)) ||
            strcmp(next_dir, dir) == 0) {
          break;
        }
        copy_str(dir, sizeof(dir), next_dir);
      }
    }

    /* 4. Follow one symlink hop if `cur` is a symlink. */
    struct stat st;
    if (lstat(cur, &st) != 0 || !S_ISLNK(st.st_mode)) break;
    char target[PATH_MAX];
    ssize_t rl = readlink(cur, target, sizeof(target) - 1);
    if (rl <= 0) break;
    target[rl] = '\0';

    char next[PATH_MAX];
    if (target[0] == '/') {
      if (!normalize_abs_path(target, next, sizeof(next))) break;
    } else {
      char parent[PATH_MAX];
      char joined[PATH_MAX * 2];
      if (!path_dirname(cur, parent, sizeof(parent)) ||
          !path_join(joined, sizeof(joined), parent, target) ||
          !normalize_abs_path(joined, next, sizeof(next))) {
        break;
      }
    }
    copy_str(cur, sizeof(cur), next);
  }
  return false;
}

static bool find_runfiles_root(const char *argv0, const char *stage2_rel,
                               char *out, size_t cap) {
  const char *rf_dir = getenv("RUNFILES_DIR");
  if (rf_dir && rf_dir[0] && is_valid_runfiles_root(rf_dir, stage2_rel)) {
    return normalize_to_abs(rf_dir, out, cap);
  }

  const char *manifest = getenv("RUNFILES_MANIFEST_FILE");
  if (manifest && manifest[0]) {
    size_t mlen = strlen(manifest);
    const char *s1 = ".runfiles_manifest";
    const char *s2 = ".runfiles/MANIFEST";
    size_t s1_len = strlen(s1);
    size_t s2_len = strlen(s2);
    char cand[PATH_MAX];
    if (mlen > s1_len && strcmp(manifest + mlen - s1_len, s1) == 0) {
      size_t keep = mlen - strlen("_manifest");
      if (keep < sizeof(cand)) {
        memcpy(cand, manifest, keep);
        cand[keep] = '\0';
        if (is_valid_runfiles_root(cand, stage2_rel)) {
          return normalize_to_abs(cand, out, cap);
        }
      }
    } else if (mlen > s2_len && strcmp(manifest + mlen - s2_len, s2) == 0) {
      size_t keep = mlen - strlen("/MANIFEST");
      if (keep < sizeof(cand)) {
        memcpy(cand, manifest, keep);
        cand[keep] = '\0';
        if (is_valid_runfiles_root(cand, stage2_rel)) {
          return normalize_to_abs(cand, out, cap);
        }
      }
    }
  }

  if (argv0 && argv0[0]) {
    if (strchr(argv0, '/') != NULL) {
      if (probe_binary_path_for_runfiles(argv0, stage2_rel, out, cap)) {
        return true;
      }
    } else {
      char path_bin[PATH_MAX];
      if (search_path_executable(argv0, path_bin, sizeof(path_bin)) &&
          probe_binary_path_for_runfiles(path_bin, stage2_rel, out, cap)) {
        return true;
      }
    }
  }

  char self_exe[PATH_MAX];
  if (get_self_exe_path(argv0, self_exe, sizeof(self_exe)) &&
      probe_binary_path_for_runfiles(self_exe, stage2_rel, out, cap)) {
    return true;
  }

  return false;
}

static bool resolve_python_via_sys_executable(const char *python_path,
                                              char *out, size_t cap) {
  int pipefd[2];
  if (pipe(pipefd) != 0) return false;

  pid_t pid = fork();
  if (pid < 0) {
    close(pipefd[0]);
    close(pipefd[1]);
    return false;
  }
  if (pid == 0) {
    close(pipefd[0]);
    if (dup2(pipefd[1], STDOUT_FILENO) < 0) _exit(127);
    close(pipefd[1]);
    char *args[] = {
        (char *)python_path,
        "-c",
        "import sys; print(sys.executable)",
        NULL,
    };
    execv(python_path, args);
    _exit(127);
  }

  close(pipefd[1]);
  char buf[PATH_MAX];
  size_t len = 0;
  while (len + 1 < sizeof(buf)) {
    ssize_t r = read(pipefd[0], buf + len, sizeof(buf) - 1 - len);
    if (r < 0) {
      if (errno == EINTR) continue;
      break;
    }
    if (r == 0) break;
    len += (size_t)r;
  }
  close(pipefd[0]);

  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) break;
  }
  if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) return false;

  buf[len] = '\0';
  while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r')) {
    buf[--len] = '\0';
  }
  if (len == 0) return false;
  return copy_str(out, cap, buf);
}

static bool resolve_actual_python(const LauncherConfig *cfg,
                                  const char *runfiles_root, char *out,
                                  size_t cap) {
  char resolved[PATH_MAX];
  const char *raw = cfg->python_binary_actual;
  if (cfg->interpreter_is_runfile) {
    char joined[PATH_MAX];
    if (!path_join(joined, sizeof(joined), runfiles_root, raw)) return false;
    if (!normalize_abs_path(joined, resolved, sizeof(resolved))) return false;
  } else if (raw[0] == '/') {
    if (!normalize_abs_path(raw, resolved, sizeof(resolved))) return false;
  } else if (strchr(raw, '/') != NULL) {
    char joined[PATH_MAX];
    if (path_join(joined, sizeof(joined), runfiles_root, raw) &&
        access(joined, X_OK) == 0) {
      if (!normalize_abs_path(joined, resolved, sizeof(resolved))) return false;
    } else if (!normalize_to_abs(raw, resolved, sizeof(resolved))) {
      return false;
    }
  } else {
    if (!search_path_executable(raw, resolved, sizeof(resolved))) {
      fprintf(stderr, "native_launcher: unable to locate '%s' on PATH\n", raw);
      return false;
    }
  }

  if (cfg->resolve_python_binary_at_runtime) {
    char probed[PATH_MAX];
    if (resolve_python_via_sys_executable(resolved, probed, sizeof(probed))) {
      return copy_str(out, cap, probed);
    }
  }
  return copy_str(out, cap, resolved);
}

/* Snapshot of Bazel-managed files and symlinks inside `<venv_root>`. */
typedef struct {
  char *rel_path;
  bool is_symlink;
  char *link_target;
  char *file_data;
  size_t file_len;
  mode_t file_mode;
} SavedEntry;

typedef struct {
  SavedEntry *items;
  size_t count;
  size_t cap;
} SavedList;

static void saved_push(SavedList *list, SavedEntry e) {
  if (list->count == list->cap) {
    list->cap = list->cap ? list->cap * 2 : 16;
    list->items = xrealloc(list->items, list->cap * sizeof(SavedEntry));
  }
  list->items[list->count++] = e;
}

static void snapshot_dir_rec(const char *venv_root, const char *rel_prefix,
                             const char *skip_bin_rel, SavedList *out) {
  char dir_path[PATH_MAX];
  if (rel_prefix[0]) {
    if (!path_join(dir_path, sizeof(dir_path), venv_root, rel_prefix)) return;
  } else {
    if (!copy_str(dir_path, sizeof(dir_path), venv_root)) return;
  }

  DIR *d = opendir(dir_path);
  if (!d) return;

  struct dirent *ent;
  while ((ent = readdir(d)) != NULL) {
    if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
      continue;
    }

    char child_rel[PATH_MAX];
    if (rel_prefix[0]) {
      if (!path_join(child_rel, sizeof(child_rel), rel_prefix, ent->d_name)) {
        continue;
      }
    } else {
      if (!copy_str(child_rel, sizeof(child_rel), ent->d_name)) continue;
    }

    if (skip_bin_rel && strcmp(child_rel, skip_bin_rel) == 0) {
      continue;
    }

    char child_full[PATH_MAX];
    if (!path_join(child_full, sizeof(child_full), venv_root, child_rel)) {
      continue;
    }

    struct stat st;
    if (lstat(child_full, &st) != 0) continue;

    if (S_ISDIR(st.st_mode)) {
      snapshot_dir_rec(venv_root, child_rel, skip_bin_rel, out);
      continue;
    }

    SavedEntry item;
    memset(&item, 0, sizeof(item));
    item.rel_path = xstrdup(child_rel);

    if (S_ISLNK(st.st_mode)) {
      char raw[PATH_MAX];
      ssize_t rl = readlink(child_full, raw, sizeof(raw) - 1);
      if (rl < 0) {
        free(item.rel_path);
        continue;
      }
      raw[rl] = '\0';

      char resolved[PATH_MAX];
      if (raw[0] == '/') {
        if (!normalize_abs_path(raw, resolved, sizeof(resolved))) {
          free(item.rel_path);
          continue;
        }
      } else {
        char joined[PATH_MAX * 2];
        if (!path_join(joined, sizeof(joined), dir_path, raw) ||
            !normalize_abs_path(joined, resolved, sizeof(resolved))) {
          free(item.rel_path);
          continue;
        }
      }

      /* If the link still points inside venv_root, try realpath() to escape
       * the mountpoint; otherwise inline file bytes so mounting tmpfs over
       * venv_root does not dangle. */
      if (is_path_inside(resolved, venv_root)) {
        char real_buf[PATH_MAX];
        if (realpath(child_full, real_buf) &&
            !is_path_inside(real_buf, venv_root)) {
          copy_str(resolved, sizeof(resolved), real_buf);
        } else {
          struct stat target_st;
          if (stat(child_full, &target_st) == 0 && S_ISREG(target_st.st_mode)) {
            item.is_symlink = false;
            item.file_data = read_file_all(child_full, &item.file_len);
            item.file_mode = target_st.st_mode & 0777;
            if (item.file_data) {
              saved_push(out, item);
              continue;
            }
          }
          free(item.rel_path);
          continue;
        }
      }

      item.is_symlink = true;
      item.link_target = xstrdup(resolved);
      saved_push(out, item);
    } else if (S_ISREG(st.st_mode)) {
      item.is_symlink = false;
      item.file_data = read_file_all(child_full, &item.file_len);
      item.file_mode = st.st_mode & 0777;
      if (item.file_data) {
        saved_push(out, item);
      } else {
        free(item.rel_path);
      }
    } else {
      free(item.rel_path);
    }
  }
  closedir(d);
}

static bool populate_recreated_venv(const char *dest_dir,
                                    const SavedList *saved,
                                    const char *bin_rel_path,
                                    const char *actual_python) {
  char path[PATH_MAX];
  bool saw_pyvenv_cfg = false;

  for (size_t i = 0; i < saved->count; i++) {
    const SavedEntry *e = &saved->items[i];
    if (strcmp(e->rel_path, "pyvenv.cfg") == 0) saw_pyvenv_cfg = true;
    if (!path_join(path, sizeof(path), dest_dir, e->rel_path)) return false;
    if (!ensure_parent_dir(path)) return false;

    if (e->is_symlink) {
      (void)unlink(path);
      if (symlink(e->link_target, path) != 0) return false;
    } else {
      if (!write_file_all(path, e->file_data, e->file_len,
                          e->file_mode ? e->file_mode : 0644)) {
        return false;
      }
    }
  }

  if (!saw_pyvenv_cfg) {
    if (!path_join(path, sizeof(path), dest_dir, "pyvenv.cfg")) return false;
    if (!write_file_all(path, "", 0, 0644)) return false;
  }

  if (!path_join(path, sizeof(path), dest_dir, bin_rel_path)) return false;
  if (!ensure_parent_dir(path)) return false;
  (void)unlink(path);
  if (symlink(actual_python, path) != 0) return false;
  return true;
}

#ifdef __linux__
static bool write_proc_file(const char *path, const char *str) {
  int fd = open(path, O_WRONLY);
  if (fd < 0) return false;
  size_t len = strlen(str);
  ssize_t w = write(fd, str, len);
  int saved = errno;
  close(fd);
  errno = saved;
  return w == (ssize_t)len;
}

static bool try_mount_tmpfs(const char *venv_root, int *err_out) {
  uid_t orig_uid = getuid();
  gid_t orig_gid = getgid();

  if (unshare(CLONE_NEWUSER | CLONE_NEWNS) != 0) {
    if (err_out) *err_out = errno;
    return false;
  }
  /* Ignore setgroups errors on kernels without /proc/self/setgroups. */
  (void)write_proc_file("/proc/self/setgroups", "deny\n");

  char map_buf[64];
  snprintf(map_buf, sizeof(map_buf), "%u %u 1\n", (unsigned)orig_uid,
           (unsigned)orig_uid);
  if (!write_proc_file("/proc/self/uid_map", map_buf)) {
    if (err_out) *err_out = errno;
    return false;
  }
  snprintf(map_buf, sizeof(map_buf), "%u %u 1\n", (unsigned)orig_gid,
           (unsigned)orig_gid);
  if (!write_proc_file("/proc/self/gid_map", map_buf)) {
    if (err_out) *err_out = errno;
    return false;
  }

  /* Ensure mounts do not propagate out of this namespace. */
  (void)mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL);

  if (mount("tmpfs", venv_root, "tmpfs", MS_NOSUID | MS_NODEV, "size=64m") !=
      0) {
    if (err_out) *err_out = errno;
    return false;
  }
  return true;
}
#endif

static char **split_additional_args(char *env_copy, size_t *out_count) {
  *out_count = 0;
  if (!env_copy || !env_copy[0]) return NULL;

  size_t cap = 8;
  char **args = xmalloc(cap * sizeof(char *));
  char *p = env_copy;
  while (*p) {
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (!*p) break;
    char *start = p;
    while (*p && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r') p++;
    if (*p) *p++ = '\0';
    if (*out_count == cap) {
      cap *= 2;
      args = xrealloc(args, cap * sizeof(char *));
    }
    args[(*out_count)++] = start;
  }
  return args;
}

static char **build_python_argv(const char *python_exe, char **extra_args,
                                size_t n_extra, const LauncherConfig *cfg,
                                const char *stage2_abs, int user_argc,
                                char **user_argv) {
  size_t total =
      1 + n_extra + cfg->n_interpreter_args + 1 + (size_t)user_argc + 1;
  char **argv = xmalloc(total * sizeof(char *));
  size_t idx = 0;
  argv[idx++] = (char *)python_exe;
  for (size_t i = 0; i < n_extra; i++) argv[idx++] = extra_args[i];
  for (size_t i = 0; i < cfg->n_interpreter_args; i++) {
    argv[idx++] = (char *)cfg->interpreter_args[i];
  }
  argv[idx++] = (char *)stage2_abs;
  for (int i = 0; i < user_argc; i++) argv[idx++] = user_argv[i];
  argv[idx] = NULL;
  return argv;
}

static volatile pid_t g_child_pid = -1;

static void forward_signal(int sig) {
  pid_t pid = g_child_pid;
  if (pid > 0) {
    (void)kill(pid, sig);
  }
}

static void install_signal_forwarder(int sig) {
  struct sigaction sa;
  memset(&sa, 0, sizeof(sa));
  sa.sa_handler = forward_signal;
  sigemptyset(&sa.sa_mask);
  sa.sa_flags = 0;
  (void)sigaction(sig, &sa, NULL);
}

int main(int argc, char **argv) {
  const char *verbose_env = getenv("RULES_PYTHON_BOOTSTRAP_VERBOSE");
  g_verbose = (verbose_env != NULL && verbose_env[0] != '\0');

  LauncherConfig cfg;
  if (!load_trailer_config(argc > 0 ? argv[0] : NULL, &cfg)) {
    return 1;
  }

  char runfiles_root[PATH_MAX];
  if (!find_runfiles_root(argc > 0 ? argv[0] : NULL, cfg.stage2_bootstrap,
                          runfiles_root, sizeof(runfiles_root))) {
    fprintf(stderr,
            "native_launcher: unable to locate runfiles root containing '%s'\n",
            cfg.stage2_bootstrap);
    return 1;
  }
  vlog("runfiles_root=%s", runfiles_root);

  if (setenv("RUNFILES_DIR", runfiles_root, 1) != 0) {
    perror("native_launcher: setenv(RUNFILES_DIR)");
    return 1;
  }

  const char *tell_rf = getenv("RULES_PYTHON_TESTING_TELL_RUNFILES_ROOT");
  if (tell_rf && tell_rf[0]) {
    (void)setenv("RULES_PYTHON_TESTING_RUNFILES_ROOT", runfiles_root, 1);
  }

  /* Match stage1_bootstrap_template.sh: default PYTHONSAFEPATH=1 only when
   * unset, preserving explicit PYTHONSAFEPATH="" opt-out. */
  if (getenv("PYTHONSAFEPATH") == NULL) {
    (void)setenv("PYTHONSAFEPATH", "1", 0);
  }
  /* Match python_bootstrap_template.txt: avoid macOS launcher env leakage. */
  (void)unsetenv("__PYVENV_LAUNCHER__");

  char *extra_env_copy = NULL;
  size_t n_extra_args = 0;
  char **extra_args = NULL;
  const char *extra_env = getenv("RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS");
  if (extra_env && extra_env[0]) {
    extra_env_copy = xstrdup(extra_env);
    extra_args = split_additional_args(extra_env_copy, &n_extra_args);
  }
  (void)unsetenv("RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS");

  char stage2_abs[PATH_MAX];
  if (!path_join(stage2_abs, sizeof(stage2_abs), runfiles_root,
                 cfg.stage2_bootstrap)) {
    fprintf(stderr, "native_launcher: stage2 path too long\n");
    return 1;
  }

  int user_argc = argc > 1 ? argc - 1 : 0;
  char **user_argv = argc > 1 ? argv + 1 : argv + argc;

  /* Fast path: build-time venv already has `<venv_root>/bin/<python>` link. */
  if (!cfg.recreate_venv_at_runtime) {
    char python_exe[PATH_MAX];
    if (cfg.python_binary && cfg.python_binary[0]) {
      if (!path_join(python_exe, sizeof(python_exe), runfiles_root,
                     cfg.python_binary)) {
        fprintf(stderr, "native_launcher: python path too long\n");
        return 1;
      }
    } else {
      if (!resolve_actual_python(&cfg, runfiles_root, python_exe,
                                 sizeof(python_exe))) {
        return 1;
      }
    }

    if (access(python_exe, X_OK) != 0) {
      fprintf(stderr, "native_launcher: interpreter not executable: %s (%s)\n",
              python_exe, strerror(errno));
      return 1;
    }

    vlog("execv(fast)=%s", python_exe);
    char **py_argv = build_python_argv(python_exe, extra_args, n_extra_args,
                                       &cfg, stage2_abs, user_argc, user_argv);
    execv(python_exe, py_argv);
    perror("native_launcher: execv");
    return 127;
  }

  /* Runtime venv materialization path (`RECREATE_VENV_AT_RUNTIME=1`). */
  char actual_python[PATH_MAX];
  if (!resolve_actual_python(&cfg, runfiles_root, actual_python,
                             sizeof(actual_python))) {
    return 1;
  }
  vlog("actual_python=%s", actual_python);

  char venv_root_abs[PATH_MAX];
  if (!path_join(venv_root_abs, sizeof(venv_root_abs), runfiles_root,
                 cfg.venv_root) ||
      !normalize_abs_path(venv_root_abs, venv_root_abs,
                          sizeof(venv_root_abs))) {
    fprintf(stderr, "native_launcher: venv root path too long\n");
    return 1;
  }

  const char *py_basename = (cfg.python_binary && cfg.python_binary[0])
                                ? path_basename(cfg.python_binary)
                                : path_basename(actual_python);
  char bin_rel_path[PATH_MAX];
  if (!path_join(bin_rel_path, sizeof(bin_rel_path), "bin", py_basename)) {
    fprintf(stderr, "native_launcher: bin path too long\n");
    return 1;
  }

  SavedList saved;
  memset(&saved, 0, sizeof(saved));
  snapshot_dir_rec(venv_root_abs, "", bin_rel_path, &saved);

  const char *mount_mode = getenv("RULES_PYTHON_VENV_MOUNT");
  bool force_mount = mount_mode && (strcmp(mount_mode, "always") == 0 ||
                                    strcmp(mount_mode, "1") == 0);
  bool disable_mount = mount_mode && (strcmp(mount_mode, "never") == 0 ||
                                      strcmp(mount_mode, "0") == 0);
  const char *extract_root = getenv("RULES_PYTHON_EXTRACT_ROOT");
  bool has_extract_root = (extract_root != NULL && extract_root[0] != '\0');

#ifdef __linux__
  /* Prefer private tmpfs mount on Linux unless disabled or overridden by
   * RULES_PYTHON_EXTRACT_ROOT. */
  if (force_mount || (!disable_mount && !has_extract_root)) {
    int mount_err = 0;
    if (try_mount_tmpfs(venv_root_abs, &mount_err)) {
      if (!populate_recreated_venv(venv_root_abs, &saved, bin_rel_path,
                                   actual_python)) {
        fprintf(stderr,
                "native_launcher: populate_recreated_venv(tmpfs) failed: %s\n",
                strerror(errno));
        return 1;
      }
      char python_exe[PATH_MAX];
      if (!path_join(python_exe, sizeof(python_exe), venv_root_abs,
                     bin_rel_path)) {
        return 1;
      }
      vlog("execv(tmpfs)=%s", python_exe);
      char **py_argv =
          build_python_argv(python_exe, extra_args, n_extra_args, &cfg,
                            stage2_abs, user_argc, user_argv);
      execv(python_exe, py_argv);
      perror("native_launcher: execv(tmpfs)");
      return 127;
    }
    if (force_mount) {
      fprintf(stderr, "native_launcher: forced tmpfs mount failed: %s\n",
              strerror(mount_err));
      return 1;
    }
    vlog("tmpfs mount unavailable, falling back to disk: %s",
         strerror(mount_err));
  }
#else
  if (force_mount) {
    fprintf(stderr,
            "native_launcher: RULES_PYTHON_VENV_MOUNT=always requires Linux\n");
    return 1;
  }
  (void)disable_mount;
#endif

  /* Reusable disk directory when RULES_PYTHON_EXTRACT_ROOT is provided. */
  if (has_extract_root) {
    char extract_abs[PATH_MAX];
    if (!normalize_to_abs(extract_root, extract_abs, sizeof(extract_abs)) ||
        !mkdir_p(extract_abs)) {
      perror("native_launcher: mkdir(RULES_PYTHON_EXTRACT_ROOT)");
      return 1;
    }
    if (!populate_recreated_venv(extract_abs, &saved, bin_rel_path,
                                 actual_python)) {
      perror("native_launcher: populate_recreated_venv(extract_root)");
      return 1;
    }
    char python_exe[PATH_MAX];
    if (!path_join(python_exe, sizeof(python_exe), extract_abs, bin_rel_path)) {
      return 1;
    }
    vlog("execv(extract_root)=%s", python_exe);
    char **py_argv = build_python_argv(python_exe, extra_args, n_extra_args,
                                       &cfg, stage2_abs, user_argc, user_argv);
    execv(python_exe, py_argv);
    perror("native_launcher: execv(extract_root)");
    return 127;
  }

  /* Ephemeral temp dir fallback: fork + forward signals + clean up on exit. */
  const char *tmp_parent = getenv("TEST_TMPDIR");
  if (!tmp_parent || !tmp_parent[0]) tmp_parent = getenv("TMPDIR");
  if (!tmp_parent || !tmp_parent[0]) tmp_parent = "/tmp";

  char tmp_dir[PATH_MAX];
  if (!path_join(tmp_dir, sizeof(tmp_dir), tmp_parent, "bazel-venv-XXXXXX")) {
    fprintf(stderr, "native_launcher: tmpdir path too long\n");
    return 1;
  }
  if (mkdtemp(tmp_dir) == NULL) {
    perror("native_launcher: mkdtemp");
    return 1;
  }

  if (!populate_recreated_venv(tmp_dir, &saved, bin_rel_path, actual_python)) {
    int saved_err = errno;
    rm_rf(tmp_dir);
    fprintf(stderr,
            "native_launcher: populate_recreated_venv(tmpdir) failed: %s\n",
            strerror(saved_err));
    return 1;
  }

  char python_exe[PATH_MAX];
  if (!path_join(python_exe, sizeof(python_exe), tmp_dir, bin_rel_path)) {
    rm_rf(tmp_dir);
    return 1;
  }
  vlog("fork+execv(tmpdir)=%s", python_exe);

  pid_t pid = fork();
  if (pid < 0) {
    perror("native_launcher: fork");
    rm_rf(tmp_dir);
    return 1;
  }
  if (pid == 0) {
    char **py_argv = build_python_argv(python_exe, extra_args, n_extra_args,
                                       &cfg, stage2_abs, user_argc, user_argv);
    execv(python_exe, py_argv);
    perror("native_launcher: execv(tmpdir)");
    _exit(127);
  }

  g_child_pid = pid;
  install_signal_forwarder(SIGINT);
  install_signal_forwarder(SIGTERM);
  install_signal_forwarder(SIGHUP);

  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) break;
  }
  rm_rf(tmp_dir);

  if (WIFEXITED(status)) return WEXITSTATUS(status);
  if (WIFSIGNALED(status)) {
    int sig = WTERMSIG(status);
    signal(sig, SIG_DFL);
    raise(sig);
    return 128 + sig;
  }
  return 1;
}
