/* pstool: proximity helper for the PoxaSuzaku manager, via the /dev/als_ps factory ioctls.
 * pstool read       one raw reading
 * pstool hold S     sensor on for S seconds, off at the end or on SIGTERM/SIGINT
 * pstool sample S   sensor on, a raw reading every 100 ms for S seconds, then off */
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define ALSPS 0x84
#define ALSPS_SET_PS_MODE     _IOW(ALSPS, 0x01, int)
#define ALSPS_GET_PS_RAW_DATA _IOR(ALSPS, 0x04, int)

static int fd = -1;

static void power(int on) { ioctl(fd, ALSPS_SET_PS_MODE, &on); }

static int raw(void) {
	int v = -1;
	return ioctl(fd, ALSPS_GET_PS_RAW_DATA, &v) < 0 ? -1 : v;
}

static void stop(int sig) { (void)sig; power(0); _exit(0); }

int main(int argc, char **argv) {
	setvbuf(stdout, NULL, _IOLBF, 0);  /* the WebUI reads samples through a pipe as they come */
	if (argc < 2) { fprintf(stderr, "usage: pstool read | hold S | sample S\n"); return 2; }
	fd = open("/dev/als_ps", O_RDWR);
	if (fd < 0) { perror("/dev/als_ps"); return 1; }
	if (!strcmp(argv[1], "read")) { printf("%d\n", raw()); return 0; }
	int s = argc > 2 ? atoi(argv[2]) : 0;
	if (s < 1 || s > 120) { fprintf(stderr, "seconds must be 1-120\n"); return 2; }
	signal(SIGTERM, stop);
	signal(SIGINT, stop);
	signal(SIGHUP, SIG_IGN);
	power(1);
	if (!strcmp(argv[1], "hold")) {
		sleep(s);
	} else if (!strcmp(argv[1], "sample")) {
		for (int i = 0; i < s * 10; i++) {
			usleep(100000);
			printf("%d\n", raw());
		}
	} else {
		power(0);
		fprintf(stderr, "bad command\n");
		return 2;
	}
	power(0);
	return 0;
}
