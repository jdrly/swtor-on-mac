// I use the runtime directory as the lease and its bin directory to announce
// a waiting game. Neither lock needs a PID file or stale-owner recovery.
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/wait.h>
#include <unistd.h>

static int game_lease(const char *runtime)
{
    int lease = open(runtime, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (lease < 0) return -1;
    int intent = openat(lease, "bin", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (intent < 0 || flock(intent, LOCK_SH) || flock(lease, LOCK_SH)) {
        close(lease);
        lease = -1;
    }
    if (intent >= 0) close(intent);
    return lease;
}

static volatile sig_atomic_t stopping;
static void stop_prep(int sig)
{
    (void)sig;
    stopping = 1;
}

static int skip_prep(int intent, const char *skip)
{
    if (stopping || (skip && !access(skip, F_OK))) return 1;
    if (flock(intent, LOCK_EX | LOCK_NB)) return 1;
    return flock(intent, LOCK_UN) != 0;
}

static int wait_prep(pid_t pid, int intent, const char *skip)
{
    if (pid < 0) return 1;
    int status, ticks = 0;
    for (;;) {
        pid_t rc = waitpid(pid, &status, WNOHANG);
        if (rc == pid) {
            if (intent >= 0 && ticks) return 5;
            return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
        }
        if (rc < 0 && errno != EINTR) return 1;
        if (intent < 0 || ticks || skip_prep(intent, skip)) {
            if (!ticks && intent >= 0) kill(pid, SIGINT);
            // I allow five seconds to drain queued compiles and flush both caches.
            if (++ticks > 250) {
                kill(pid, SIGKILL);
                while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
                return intent >= 0 ? 5 : 1;
            }
        }
        usleep(20000);
    }
}

static int server_command(const char *server, const char *option)
{
    pid_t pid = fork();
    if (!pid) {
        dup2(STDERR_FILENO, STDOUT_FILENO);
        execl(server, server, option, (char *)NULL);
        _exit(127);
    }
    return wait_prep(pid, -1, NULL);
}

static int prewarm(const char *runtime, const char *server, char **args)
{
    const char *skip = getenv("SWTOR_PREWARM_SKIP");
    signal(SIGTERM, stop_prep);
    signal(SIGINT, stop_prep);
    signal(SIGHUP, stop_prep);
    int lease = open(runtime, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (lease < 0 || flock(lease, LOCK_EX | LOCK_NB)) return 5;
    int intent = openat(lease, "bin", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (intent < 0 || skip_prep(intent, skip)) return 5;

    pid_t pid = fork();
    if (pid < 0) return 1;
    if (!pid) {
        execv(args[0], args);
        _exit(127);
    }
    int result = wait_prep(pid, intent, skip);
    if (server_command(server, "-w")) {
        const char *prefix = getenv("WINEPREFIX");
        if (!prefix || *prefix != '/' || strcmp(strrchr(prefix, '/'), "/prefix-prewarm-arm64")) return 1;
        server_command(server, "-k");
        if (server_command(server, "-w")) return 1;
    }
    return result;
}
