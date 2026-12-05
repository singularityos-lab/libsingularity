namespace Singularity.Remote {

    public class EdgeColor : Object {
        private const uint FOURCC_ABGR8888 = 0x34324241;
        private const uint FOURCC_XBGR8888 = 0x34324258;
        private const uint FOURCC_ARGB8888 = 0x34325241;
        private const uint FOURCC_XRGB8888 = 0x34325258;
        private const ulong DMA_BUF_IOCTL_SYNC = 0x40086200;
        private const uint64 SYNC_READ = 1;
        private const uint64 SYNC_END = 4;
        private const int SAMPLES = 9;
        private const int AGREEING = 6;
        private const int TOLERANCE = 6;
        private const uint OPAQUE = 250;

        public static Gdk.RGBA? sample (int fd, uint fourcc, uint width, uint height, uint stride, uint offset, uint row) {
            int red_at;
            int blue_at;
            bool alpha;
            if (!layout (fourcc, out red_at, out blue_at, out alpha)) return null;
            if (fd < 0 || width < SAMPLES || height == 0 || stride < width * 4) return null;
            uint line = uint.min (row, height - 1);
            size_t size = (size_t) offset + (size_t) stride * (line + 1);
            void* mapping = Posix.mmap (null, size, Posix.PROT_READ, Posix.MAP_SHARED, fd, 0);
            if (mapping == Posix.MAP_FAILED) return null;
            uint64 flags = SYNC_READ;
            Posix.ioctl (fd, (int) DMA_BUF_IOCTL_SYNC, &flags);
            uint8* pixels = (uint8*) mapping + offset + (size_t) stride * line;
            var seen = new uint32[SAMPLES];
            for (int i = 0; i < SAMPLES; i++) {
                uint x = width * (2 * i + 1) / (2 * SAMPLES);
                uint8* pixel = pixels + (size_t) x * 4;
                uint32 opacity = alpha ? pixel[3] : 255;
                seen[i] = ((uint32) pixel[red_at] << 24) | ((uint32) pixel[1] << 16) | ((uint32) pixel[blue_at] << 8) | opacity;
            }
            flags = SYNC_READ | SYNC_END;
            Posix.ioctl (fd, (int) DMA_BUF_IOCTL_SYNC, &flags);
            Posix.munmap (mapping, size);
            return agreed (seen);
        }

        public static bool same (Gdk.RGBA? first, Gdk.RGBA? second) {
            if (first == null || second == null) return first == null && second == null;
            return first.equal (second);
        }

        private static bool layout (uint fourcc, out int red_at, out int blue_at, out bool alpha) {
            red_at = 0;
            blue_at = 2;
            alpha = fourcc == FOURCC_ABGR8888 || fourcc == FOURCC_ARGB8888;
            if (fourcc == FOURCC_ABGR8888 || fourcc == FOURCC_XBGR8888) return true;
            red_at = 2;
            blue_at = 0;
            return fourcc == FOURCC_ARGB8888 || fourcc == FOURCC_XRGB8888;
        }

        private static Gdk.RGBA? agreed (uint32[] seen) {
            int best = 0;
            int most = 0;
            for (int i = 0; i < seen.length; i++) {
                int count = 0;
                foreach (var other in seen) {
                    if (close (seen[i], other)) count++;
                }
                if (count > most) {
                    most = count;
                    best = i;
                }
            }
            uint32 chosen = seen[best];
            if (most < AGREEING || (chosen & 0xff) < OPAQUE) return null;
            return Gdk.RGBA () {
                red = (float) (chosen >> 24) / 255f,
                green = (float) ((chosen >> 16) & 0xff) / 255f,
                blue = (float) ((chosen >> 8) & 0xff) / 255f,
                alpha = 1f
            };
        }

        private static bool close (uint32 first, uint32 second) {
            for (int shift = 8; shift <= 24; shift += 8) {
                int difference = (int) ((first >> shift) & 0xff) - (int) ((second >> shift) & 0xff);
                if (difference.abs () > TOLERANCE) return false;
            }
            return true;
        }
    }
}
