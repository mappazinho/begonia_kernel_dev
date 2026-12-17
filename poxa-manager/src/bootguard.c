/* bootguard FILE: deletes FILE when a normal restart or power-off starts.
 * FILE left over at the next boot = the phone froze, crashed or was forced off. */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/system_properties.h>
#include <unistd.h>

int main(int argc, char **argv) {
	char v[PROP_VALUE_MAX], dir[256];
	uint32_t serial = 0;
	if (argc < 2) return 2;
	int fd = open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
	if (fd >= 0) { if (write(fd, "-1000", 5) < 0) perror("oom_score_adj"); close(fd); }
	snprintf(dir, sizeof(dir), "%s", argv[1]);
	char *s = strrchr(dir, '/');
	if (!s) return 2;
	*s = 0;
	while (__system_property_get("sys.powerctl", v) <= 0 && __system_property_get("sys.shutdown.requested", v) <= 0)
		__system_property_wait(NULL, serial, &serial, NULL);	/* sleeps until any property changes */
	unlink(argv[1]);
	fd = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	if (fd >= 0) fsync(fd);
	return 0;
}
