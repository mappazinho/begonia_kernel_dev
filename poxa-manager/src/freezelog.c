/* freezelog DIR: saves the kernel log and a battery/CPU line to DIR/cur.log every second until it is killed.
 * A check that hangs for STALL_S seconds counts as a freeze: the kernel then lists the stuck processes in its log.
 * Each thing that can hang has its own thread, so the main one keeps recording. */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifdef __ANDROID__
#include <sys/system_properties.h>
#endif

#ifndef KMSG
#define KMSG "/dev/kmsg"
#define SYSRQ "/proc/sysrq-trigger"
#define PROBE "/system/framework/framework.jar"
#define LOCK "/dev/poxa_freezelog"
#endif
#define STALL_S 5
#define MAX_LOG (2 << 20)	/* cur.log and old.log together keep the last 2-4 MB */
#define BUFSZ (512 << 10)
#define MAX_REPORTS 3		/* per boot */

static char bufs[2][BUFSZ];
static int cur, lost;
static size_t len;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static const char *dir;
static char script[256];

enum { SAMPLE, WRITE, READ, FORK, NJOBS };
static const char *const job_name[NJOBS] = { "battery reading", "storage write", "system file read", "process start" };
static volatile long busy[NJOBS];	/* ms when the running check began, 0 = idle */

/* does not count time asleep, so suspend is never a freeze */
static long now_ms(void) {
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000L + t.tv_nsec / 1000000;
}

static void add(const char *fmt, ...) {
	char l[1200];
	va_list ap;
	va_start(ap, fmt);
	int n = vsnprintf(l, sizeof(l), fmt, ap);
	va_end(ap);
	if (n >= (int)sizeof(l)) { n = sizeof(l) - 1; l[n - 1] = '\n'; }
	pthread_mutex_lock(&mu);
	if (len + n <= BUFSZ) { memcpy(bufs[cur] + len, l, n); len += n; }
	else lost++;
	pthread_mutex_unlock(&mu);
}

static const char *rd(const char *path, char *b, size_t n) {
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	ssize_t r = fd < 0 ? -1 : read(fd, b, n - 1);
	if (fd >= 0) close(fd);
	if (r <= 0) return "-";
	b[r] = 0;
	b[strcspn(b, "\n")] = 0;
	return b;
}

/* "some avg10=1.23 ..." -> 1.23 */
static const char *psi(const char *path, char *b, size_t n) {
	const char *s = rd(path, b, n), *a = strstr(s, "avg10=");
	if (!a) return "-";
	a += 6;
	b[(a - b) + strcspn(a, " ")] = 0;
	return a;
}

static void *sampler(void *x) {
	(void)x;
	for (;; sleep(1)) {
#define B "/sys/class/power_supply/battery/"
#define C "/sys/devices/system/cpu/"
		char b[12][128], t[16];
		time_t w = time(NULL);
		struct tm tm;
		long start = now_ms();
		busy[SAMPLE] = start;
		strftime(t, sizeof(t), "%H:%M:%S", localtime_r(&w, &tm));
		const char *load = rd("/proc/loadavg", b[11], 128);
		add("S %s up=%ld cap=%s st=%s v=%s i=%s t=%s cpus=%s f0=%s f6=%s lbat=%s psi=%s/%s/%s load=%.*s\n", t, start / 1000,
		    rd(B "capacity", b[0], 128), rd(B "status", b[1], 128), rd(B "voltage_now", b[2], 128),
		    rd(B "current_now", b[3], 128), rd(B "temp", b[4], 128), rd(C "online", b[5], 128),
		    rd(C "cpufreq/policy0/scaling_cur_freq", b[6], 128), rd(C "cpufreq/policy6/scaling_cur_freq", b[7], 128),
		    rd("/sys/devices/platform/1000d000.pwrap/1000d000.pwrap:mt6359-pmic/mt-pmic/low_battery_protect_level", b[8], 128),
		    psi("/proc/pressure/cpu", b[9], 128), psi("/proc/pressure/io", b[10], 128),
		    psi("/proc/pressure/memory", t, sizeof(t)), (int)strcspn(load, " "), load);
		busy[SAMPLE] = 0;
	}
	return NULL;
}

static void *writer(void *x) {
	(void)x;
	char a[256], o[256];
	snprintf(a, sizeof(a), "%s/cur.log", dir);
	snprintf(o, sizeof(o), "%s/old.log", dir);
	int fd = -1;
	long size = 0;
	for (;; sleep(1)) {
		pthread_mutex_lock(&mu);
		int b = cur, l = lost;
		size_t n = len, off = 0;
		cur ^= 1; len = 0; lost = 0;
		pthread_mutex_unlock(&mu);
		busy[WRITE] = now_ms();
		if (fd < 0) { fd = open(a, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600); size = 0; }
		while (fd >= 0 && off < n) {
			ssize_t w = write(fd, bufs[b] + off, n - off);
			if (w < 0 && errno == EINTR) continue;
			if (w <= 0) break;	/* storage full: drop it, try again next second */
			off += w;
		}
		if (fd >= 0) fdatasync(fd);
		busy[WRITE] = 0;
		if (l) add("# %d lines lost\n", l);
		if ((size += off) > MAX_LOG) { close(fd); fd = -1; rename(a, o); }
	}
	return NULL;
}

/* a read that really reaches the read-only system partition: one random page, dropped from the cache first */
static void *reader(void *x) {
	(void)x;
	for (;; sleep(2)) {
		char pg[4096];
		struct stat st;
		busy[READ] = now_ms();
		int fd = open(PROBE, O_RDONLY | O_CLOEXEC);
		if (fd >= 0 && !fstat(fd, &st) && st.st_size > 4096) {
			off_t at = (off_t)(random() % (st.st_size / 4096)) * 4096;
			posix_fadvise(fd, at, 4096, POSIX_FADV_DONTNEED);
			if (pread(fd, pg, sizeof(pg), at) < 0) add("# probe read: %s\n", strerror(errno));
		}
		if (fd >= 0) close(fd);
		busy[READ] = 0;
	}
	return NULL;
}

static void *forker(void *x) {
	(void)x;
	for (;; sleep(2)) {
		busy[FORK] = now_ms();
		pid_t p = fork();
		if (!p) _exit(0);
		if (p > 0) waitpid(p, NULL, 0);
		busy[FORK] = 0;
	}
	return NULL;
}

/* both are set as soon as a normal restart or power-off starts */
static int shutting_down(void) {
#ifdef __ANDROID__
	char v[PROP_VALUE_MAX];
	return __system_property_get("sys.powerctl", v) > 0 || __system_property_get("sys.shutdown.requested", v) > 0;
#else
	return getenv("FL_DOWN") && !access(getenv("FL_DOWN"), F_OK);
#endif
}

static void report(const char *what) {
	static int made;
	if (made++ >= MAX_REPORTS) return;
	pid_t p = fork();
	if (p) { if (p > 0) waitpid(p, NULL, 0); return; }
	/* twice, so nobody has to wait for the script */
	if (fork()) _exit(0);
	execl("/system/bin/sh", "sh", script, "live", what, (char *)NULL);
	_exit(1);
}

/* own thread: the list is longer than the kernel's 32 KB log buffer, so the main one must read while it is written */
static volatile int dumping;
static void *blocked(void *x) {
	(void)x;
	int fd = open(SYSRQ, O_WRONLY | O_CLOEXEC);
	if (fd >= 0) {
		if (write(fd, "w", 1) < 0) add("# sysrq: %s\n", strerror(errno));
		close(fd);
	}
	dumping = 0;
	return NULL;
}

static int start(void *(*f)(void *)) {
	pthread_t t;
	pthread_attr_t a;
	pthread_attr_init(&a);
	pthread_attr_setstacksize(&a, 64 << 10);	/* mlockall keeps all of it in memory */
	if (pthread_create(&t, &a, f, NULL)) { add("# a thread did not start\n"); return -1; }
	pthread_detach(t);
	return 0;
}

int main(int argc, char **argv) {
	if (argc < 2) { fprintf(stderr, "usage: freezelog DIR [report script]\n"); return 2; }
	dir = argv[1];
	if (argc > 2) snprintf(script, sizeof(script), "%s", argv[2]);
	int lk = open(LOCK, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
	if (lk < 0 || flock(lk, LOCK_EX | LOCK_NB)) return 0;	/* already recording */
	int adj = open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
	if (adj >= 0) { if (write(adj, "-1000", 5) < 0) perror("oom_score_adj"); close(adj); }
	setpriority(PRIO_PROCESS, 0, -10);
	mlockall(MCL_CURRENT | MCL_FUTURE);	/* keep running when storage is stuck */
	srandom(time(NULL));
	int km = open(KMSG, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
	add("# recording\n");
	if (km < 0) add("# no kernel log: %s\n", strerror(errno));
	start(sampler); start(writer); start(reader); start(forker);

	long last = now_ms(), stall = 0, dumped = 0, soft = 0;
	int down = 0, fresh = 0;
	for (;;) {
		struct pollfd p = { km, POLLIN, 0 };
		poll(&p, km >= 0, 1000);
		for (int i = 0; km >= 0 && i < 5000; i++) {
			static char r[8192];
			char *m;
			ssize_t n = read(km, r, sizeof(r) - 1);
			if (n < 0 && errno == EPIPE) { add("# kernel log overran\n"); continue; }
			if (n < 0 && errno == EINVAL) continue;
			if (n <= 0) break;
			r[n] = 0;
			if (!(m = strchr(r, ';'))) continue;
			m[1 + strcspn(m + 1, "\n")] = 0;
			long long us = 0;
			sscanf(r, "%*u,%*u,%lld", &us);
			add("[%lld.%06lld] %s\n", us / 1000000, us % 1000000, m + 1);
			/* a restart of Android alone; lines from before the recorder started don't count */
			if (fresh && strstr(m, "init: Service 'zygote") && (strstr(m, "received signal") || strstr(m, "exited with")))
				soft = now_ms();
		}
		fresh = 1;
		if (!dumping) usleep(200000);	/* the log comes in bursts: wake at most 5 times a second */

		long t = now_ms(), gap = t - last;
		last = t;
		if (!down && shutting_down()) { down = 1; add("# normal shutdown\n"); }
		if (down) continue;
		if (gap > STALL_S * 1000L) add("# FREEZE: the recorder itself stood still for %ld ms\n", gap);
		int hung = 0;
		for (int j = 0; j < NJOBS; j++) {
			long b = busy[j];
			if (!b || t - b < STALL_S * 1000L) continue;
			hung = 1;
			if (!stall || t - dumped > 30000) add("# FREEZE: %s stuck for %ld ms\n", job_name[j], t - b);
		}
		if (hung && (!stall || (t - dumped > 30000 && t - stall < 70000))) {
			dumping = 1;
			if (start(blocked)) dumping = 0;
			dumped = t;
		}
		if (hung && !stall) stall = t;
		if (!hung && (stall || gap > STALL_S * 1000L)) {
			add("# FREEZE over after about %ld ms\n", stall ? t - stall + STALL_S * 1000L : gap);
			stall = 0;
			sleep(2);	/* let the writer save it first */
			last = now_ms();
			report("freeze");
		}
		if (soft && t - soft > 10000) { soft = 0; report("ui"); }
	}
}
