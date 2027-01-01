/*
 * expandfs - gives the data partition of the microSD the whole card, without
 * ever leaving the card unable to start.
 *
 * The image that is written to the card has a small partition: this moves the
 * data to a new one that fills the rest of the card. The old partition is not
 * touched until the new one is complete, and the change from one to the other
 * is a single sector (the partition table). Whenever the power goes, the card
 * starts: either as it was, or finished.
 *
 * Busybox is built without fdisk, hence this program. It writes the partition
 * table, counts the files and compares them; formatting and copying are done by
 * rcS, in this order:
 *
 *   expandfs -n <disk>       is there anything to gain? Writes nothing
 *   expandfs -l <dir>        how many files and folders are there?
 *   expandfs -a <disk>       add partition 2, in the free space after partition 1
 *   ...                      rcS formats partition 2 and copies the files
 *   expandfs -d <dir> <dir>  are they the same? A number every fifty files, and
 *                            in the end "same", or what is different
 *   expandfs -c <disk>       partition 2 becomes partition 1, and the only one
 *   expandfs -r <disk>       it went wrong: remove partition 2
 *
 * It can be run again after an interruption at any point.
 *
 * Counting and comparing are here because of the time they take in a FAT: each
 * name that is looked for costs a walk through its whole folder, and the folder
 * with the pictures of the games has thousands of them.
 *
 * Exit code: 0 = done (or, with -n and -d: yes)
 *            1 = nothing to do: already expanded, no room to gain, or a card that
 *                is too small; nothing has been written (with -d: not the same,
 *                with -l: it cannot be read)
 *            2 = error, or a card that is not ours: the partition table is the
 *                one that was there
 *            3 = written, but the kernel still goes by the old table: the
 *                console has to be switched off and on
 */

#define _FILE_OFFSET_BITS 64
#define _GNU_SOURCE

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <stdint.h>
#include <dirent.h>
#include <limits.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <linux/fs.h>

#define SECTOR_SIZE     512u
#define MBR_PARTS       0x1BE
#define MBR_PART_SIZE   16
#define MBR_SIGNATURE   0x1FE

/* FAT32 up to 32 GB: beyond that the space stays unused. */
#define MAX_SECTORS     (32ull * 1024 * 1024 * 1024 / SECTOR_SIZE)

/* The new partition has to be at least this large. A smaller FAT32 would have
   clusters of one sector, and cards that small have been seen to start once and
   never again: better to leave them as they are, and working. It also has to be
   larger than the old one. */
#define MIN_SECTORS     (512ull * 1024 * 1024 / SECTOR_SIZE)

/* It starts on a multiple of 4 MiB, the usual erase block of a card. */
#define ALIGNMENT       (4ull * 1024 * 1024 / SECTOR_SIZE)

/* Where the image puts partition 1. Anywhere else, the card has already been
   expanded, or it is somebody else's. */
#define IMAGE_START     2048u

#define TYPE_FAT32_LBA  0x0C
#define ACTIVE          0x80

/* In the boot sector of a FAT32 */
#define BOOT_HIDDEN     0x1C
#define BOOT_SECTORS    0x20
#define BOOT_BACKUP     0x32
#define BOOT_TYPE       0x52

struct part {
	unsigned char active, type;
	uint32_t start, size;
};

static uint32_t get_le32(const unsigned char* p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
	       ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void put_le32(unsigned char* p, uint32_t v)
{
	p[0] = (unsigned char)(v         & 0xff);
	p[1] = (unsigned char)((v >>  8) & 0xff);
	p[2] = (unsigned char)((v >> 16) & 0xff);
	p[3] = (unsigned char)((v >> 24) & 0xff);
}

static struct part get_part(const unsigned char* mbr, int n)
{
	const unsigned char* p = mbr + MBR_PARTS + n * MBR_PART_SIZE;
	struct part r;

	r.active = p[0];
	r.type   = p[4];
	r.start  = get_le32(p + 8);
	r.size   = get_le32(p + 12);
	return r;
}

static void put_part(unsigned char* mbr, int n, const struct part* r)
{
	unsigned char* p = mbr + MBR_PARTS + n * MBR_PART_SIZE;

	memset(p, 0, MBR_PART_SIZE);
	if (r == NULL)
		return;

	/* Nobody needs the CHS fields any more, but they have to say "use the
	   LBA", or some tools get suspicious. */
	p[0] = r->active;
	p[1] = p[5] = 0xFE;
	p[2] = p[6] = 0xFF;
	p[3] = p[7] = 0xFF;
	p[4] = r->type;
	put_le32(p + 8, r->start);
	put_le32(p + 12, r->size);
}

static int is_fat(unsigned char type)
{
	/* 0x0B and 0x0C are FAT32, 0x0E and 0x06 FAT16 */
	return type == 0x0B || type == 0x0C || type == 0x0E || type == 0x06;
}

static int fail(int fd, const char* what, const char* why)
{
	fprintf(stderr, "expandfs: %s%s%s\n", what, why ? ": " : "", why ? why : "");
	if (fd >= 0)
		close(fd);
	return 2;
}

static int read_fat32(int fd, const struct part* r, unsigned char* boot)
{
	return pread(fd, boot, SECTOR_SIZE, (off_t)r->start * SECTOR_SIZE) == (ssize_t)SECTOR_SIZE &&
	       boot[MBR_SIGNATURE] == 0x55 && boot[MBR_SIGNATURE + 1] == 0xAA &&
	       memcmp(boot + BOOT_TYPE, "FAT32", 5) == 0;
}

/* The new partition is about to become the only one: there must be a FAT32 in
   it. Its "hidden sectors" are the sectors before the partition; busybox's
   mkfs.vfat leaves a zero there, which makes Windows treat the card as one to be
   repaired, and write on it, as soon as it sees it. */
static int finish_fat32(int fd, const struct part* r)
{
	unsigned char boot[SECTOR_SIZE];
	const off_t at = (off_t)r->start * SECTOR_SIZE;
	unsigned int backup;

	if (!read_fat32(fd, r, boot))
		return -1;

	put_le32(boot + BOOT_HIDDEN, r->start);
	backup = boot[BOOT_BACKUP] | (unsigned int)boot[BOOT_BACKUP + 1] << 8;

	if (pwrite(fd, boot, SECTOR_SIZE, at) != (ssize_t)SECTOR_SIZE)
		return -1;
	if (backup > 0 && backup < 32 &&
	    pwrite(fd, boot, SECTOR_SIZE, at + (off_t)backup * SECTOR_SIZE) != (ssize_t)SECTOR_SIZE)
		return -1;
	return fsync(fd);
}

/* One sector: on the card it is there or it is not. */
static int write_table(int fd, const unsigned char* mbr, int is_file)
{
	unsigned char now[SECTOR_SIZE];
	int tries = 0;

	if (pwrite(fd, mbr, SECTOR_SIZE, 0) != (ssize_t)SECTOR_SIZE || fsync(fd) != 0) {
		const int why = errno;

		/* It may have got there all the same: what counts is what the card says,
		   not what the kernel remembers of it */
		ioctl(fd, BLKFLSBUF, 0);
		if (pread(fd, now, SECTOR_SIZE, 0) != (ssize_t)SECTOR_SIZE ||
		    memcmp(now, mbr, SECTOR_SIZE) != 0)
			return fail(fd, "cannot write the partition table", strerror(why));
	}

	/* Without this the kernel goes on with the old table. It refuses while a
	   partition of the card is mounted (rcS unmounts it first), and also if
	   somebody is opening the disk just then: that lasts a moment. */
	while (!is_file && ioctl(fd, BLKRRPART, 0) != 0) {
		if (errno != EBUSY || ++tries == 10) {
			fail(fd, "BLKRRPART", strerror(errno));
			return 3;
		}
		usleep(100000);
	}

	close(fd);
	return 0;
}

/* ---- the files ---------------------------------------------------------- */

/* The next entry of a folder, and whether it is a folder itself: the FAT driver
   tells without having to look for it again. */
static struct dirent* next_entry(DIR* dir, int* is_dir, const char* path)
{
	struct dirent* e;
	struct stat st;
	char full[PATH_MAX];

	do {
		e = readdir(dir);
	} while (e != NULL && (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0));

	if (e != NULL) {
		*is_dir = e->d_type == DT_DIR;
		if (e->d_type == DT_UNKNOWN) {
			snprintf(full, sizeof(full), "%s/%s", path, e->d_name);
			*is_dir = stat(full, &st) == 0 && S_ISDIR(st.st_mode);
		}
	}
	return e;
}

/* How many there are in a folder and, if deep, in all those inside it. Less than
   zero: it cannot be read. */
static long count_files(const char* path, int deep)
{
	char inner[PATH_MAX];
	DIR* dir = opendir(path);
	struct dirent* e;
	long n = 0, more;
	int is_dir;

	if (dir == NULL)
		return -1;
	while ((e = next_entry(dir, &is_dir, path)) != NULL) {
		n++;
		if (!deep || !is_dir)
			continue;
		snprintf(inner, sizeof(inner), "%s/%s", path, e->d_name);
		more = count_files(inner, deep);
		if (more < 0) {
			n = -1;
			break;
		}
		n += more;
	}
	closedir(dir);
	return n;
}

static int same_contents(const char* one, const char* other)
{
	static unsigned char a[64 * 1024], b[sizeof(a)];
	const int fa = open(one, O_RDONLY), fb = open(other, O_RDONLY);
	int same = fa >= 0 && fb >= 0;

	while (same) {
		ssize_t na = read(fa, a, sizeof(a)), nb = 0, n;

		/* the two of them may not give the same amount at a time */
		while (nb < na && (n = read(fb, b + nb, na - nb)) > 0)
			nb += n;
		same = na >= 0 && nb == na && memcmp(a, b, na) == 0;
		if (na == 0) {
			same = same && read(fb, b, 1) == 0;
			break;
		}
	}
	if (fa >= 0) close(fa);
	if (fb >= 0) close(fb);
	return same;
}

static int same_files(const char* one, const char* other, long* done)
{
	char a[PATH_MAX], b[PATH_MAX];
	DIR* dir = opendir(one);
	struct dirent* e;
	long n = 0;
	int is_dir, same = dir != NULL;

	while (same && (e = next_entry(dir, &is_dir, one)) != NULL) {
		n++;
		if (++*done % 50 == 0) {
			printf("%ld\n", *done);
			fflush(stdout);
		}
		snprintf(a, sizeof(a), "%s/%s", one, e->d_name);
		snprintf(b, sizeof(b), "%s/%s", other, e->d_name);
		if (is_dir) {
			same = same_files(a, b, done);
			continue;
		}
		same = same_contents(a, b);
		if (!same)
			printf("not the same: %s\n", a);
	}
	if (dir == NULL || (same && count_files(other, 0) != n)) {
		printf("not the same: %s\n", one);
		same = 0;
	}
	if (dir != NULL)
		closedir(dir);
	return same;
}

int main(int argc, char** argv)
{
	unsigned char mbr[SECTOR_SIZE], boot[SECTOR_SIZE];
	uint64_t disk_bytes = 0, limit, start, end;
	struct part first, second, wanted;
	struct stat st;
	int fd, is_file, ours;
	char mode;

	if (argc == 3 && strcmp(argv[1], "-l") == 0) {
		const long n = count_files(argv[2], 1);

		printf("%ld\n", n < 0 ? 0 : n);
		return n < 0;
	}
	if (argc == 4 && strcmp(argv[1], "-d") == 0) {
		long done = 0;
		const int same = same_files(argv[2], argv[3], &done);

		if (same)
			printf("same\n");
		return !same;
	}
	if (argc != 3 || argv[1][0] != '-' || strlen(argv[1]) != 2 ||
	    strchr("nacr", argv[1][1]) == NULL) {
		fprintf(stderr, "usage: expandfs -n|-a|-c|-r <disk>, -l <dir>, -d <dir> <dir>\n");
		return 2;
	}
	mode = argv[1][1];

	fd = open(argv[2], mode == 'n' ? O_RDONLY : O_RDWR);
	if (fd < 0)
		return fail(fd, argv[2], strerror(errno));

	if (read(fd, mbr, SECTOR_SIZE) != (ssize_t)SECTOR_SIZE)
		return fail(fd, "cannot read the partition table", NULL);

	if (mbr[MBR_SIGNATURE] != 0x55 || mbr[MBR_SIGNATURE + 1] != 0xAA)
		return fail(fd, "no partition table, leaving it alone", NULL);

	first  = get_part(mbr, 0);
	second = get_part(mbr, 1);

	if (!is_fat(first.type) || first.start == 0 || first.size == 0)
		return fail(fd, "partition 1 is not a FAT one, leaving it alone", NULL);

	if (first.start != IMAGE_START) {
		printf("expandfs: already expanded, or not our card\n");
		close(fd);
		return 1;
	}

	/* The first versions made the partition larger and then the filesystem in it
	   again: if the power went in between, the partition is large and the files
	   are still in the small filesystem. What counts is the filesystem. */
	if (read_fat32(fd, &first, boot)) {
		const uint32_t used = get_le32(boot + BOOT_SECTORS);

		if (used > 0 && used < first.size) {
			first.size = used;
			put_le32(mbr + MBR_PARTS + 12, used);
		}
	}

	/* A plain file has no disk ioctls and its size is its length. This is for
	   trying the program on an image; never used on the console. */
	is_file = fstat(fd, &st) == 0 && S_ISREG(st.st_mode);
	if (is_file)
		disk_bytes = (uint64_t)st.st_size;
	else if (ioctl(fd, BLKGETSIZE64, &disk_bytes) != 0)
		return fail(fd, "BLKGETSIZE64", strerror(errno));

	limit = disk_bytes / SECTOR_SIZE;
	if (limit > MAX_SECTORS)
		limit = MAX_SECTORS;

	/* The new partition: from the end of the old one to the end of the card. */
	end   = (uint64_t)first.start + first.size;
	start = (end + ALIGNMENT - 1) / ALIGNMENT * ALIGNMENT;

	if (limit < start || limit - start < MIN_SECTORS || limit - start <= first.size) {
		printf("expandfs: nothing to gain, leaving it as it is\n");
		close(fd);
		return 1;
	}

	wanted.active = 0;
	wanted.type   = TYPE_FAT32_LBA;
	wanted.start  = (uint32_t)start;
	wanted.size   = (uint32_t)(limit - start);

	/* Anything else on the card belongs to somebody else. Our own partition 2
	   may be there if the power went while the files were being copied. */
	ours = second.type == wanted.type && second.start == wanted.start &&
	       second.size == wanted.size;
	if ((second.type != 0 && !ours) ||
	    get_part(mbr, 2).type != 0 || get_part(mbr, 3).type != 0)
		return fail(fd, "there are other partitions, leaving them alone", NULL);

	printf("expandfs: card of %llu MB, from %u MB to %u MB\n",
	       (unsigned long long)(disk_bytes / (1024 * 1024)),
	       first.size / 2048, wanted.size / 2048);

	switch (mode) {
	case 'n':
		close(fd);
		return 0;

	case 'a':
		/* Partition 1 stays the active one: until the end it is the one the
		   card starts from. */
		put_part(mbr, 1, &wanted);
		return write_table(fd, mbr, is_file);

	case 'r':
		/* Half a partition would only puzzle whoever looks at the card */
		if (!ours) {
			close(fd);
			return 1;
		}
		put_part(mbr, 1, NULL);
		return write_table(fd, mbr, is_file);

	default:
		if (!ours)
			return fail(fd, "there is no partition 2 to switch to", NULL);
		if (finish_fat32(fd, &wanted) != 0)
			return fail(fd, "partition 2 is not ready, leaving it alone", NULL);
		wanted.active = ACTIVE;
		put_part(mbr, 0, &wanted);
		put_part(mbr, 1, NULL);
		return write_table(fd, mbr, is_file);
	}
}
