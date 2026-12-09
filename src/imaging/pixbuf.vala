namespace Singularity.Imaging {

    public Sit.Texture texture_from_pixbuf(Gdk.Pixbuf pixbuf) {
        var format = pixbuf.has_alpha ? Sit.MemoryFormat.R8G8B8A8 : Sit.MemoryFormat.R8G8B8;
        return new Sit.MemoryTexture(pixbuf.width, pixbuf.height, format, pixbuf.read_pixel_bytes(), pixbuf.rowstride);
    }

    public Gdk.Pixbuf pixbuf_from_texture(Sit.Texture texture) {
        var downloader = new Sit.TextureDownloader(texture);
        downloader.set_format(Sit.MemoryFormat.R8G8B8A8);
        size_t stride;
        var bytes = downloader.download_bytes(out stride);
        return new Gdk.Pixbuf.from_bytes(bytes, Gdk.Colorspace.RGB, true, 8,
                                         texture.get_width(), texture.get_height(), (int) stride);
    }

    public Cairo.ImageSurface surface_from_pixbuf(Gdk.Pixbuf pixbuf) {
        int width = pixbuf.width;
        int height = pixbuf.height;
        int channels = pixbuf.n_channels;
        bool alpha = pixbuf.has_alpha;
        var surface = new Cairo.ImageSurface(alpha ? Cairo.Format.ARGB32 : Cairo.Format.RGB24, width, height);
        surface.flush();
        uint8* target = (uint8*) surface.get_data();
        int target_stride = surface.get_stride();
        var pixels = pixbuf.read_pixel_bytes();
        uint8* source = (uint8*) pixels.get_data();
        int source_stride = pixbuf.rowstride;
        for (int y = 0; y < height; y++) {
            uint8* from = source + y * source_stride;
            uint32* to = (uint32*) (target + y * target_stride);
            for (int x = 0; x < width; x++) {
                uint32 red = from[x * channels];
                uint32 green = from[x * channels + 1];
                uint32 blue = from[x * channels + 2];
                uint32 opacity = alpha ? from[x * channels + 3] : 255;
                if (opacity < 255) {
                    red = (red * opacity + 127) / 255;
                    green = (green * opacity + 127) / 255;
                    blue = (blue * opacity + 127) / 255;
                }
                to[x] = (opacity << 24) | (red << 16) | (green << 8) | blue;
            }
        }
        surface.mark_dirty();
        return surface;
    }

    public void cairo_set_source_pixbuf(Cairo.Context cr, Gdk.Pixbuf pixbuf, double x, double y) {
        cr.set_source_surface(surface_from_pixbuf(pixbuf), x, y);
    }

    public Gdk.Pixbuf pixbuf_from_surface(Cairo.ImageSurface surface, int x, int y, int width, int height) {
        surface.flush();
        bool alpha = surface.get_format() != Cairo.Format.RGB24;
        var pixbuf = new Gdk.Pixbuf(Gdk.Colorspace.RGB, true, 8, width, height);
        uint8* source = (uint8*) surface.get_data();
        int source_stride = surface.get_stride();
        uint8* target = (uint8*) pixbuf.get_pixels();
        int target_stride = pixbuf.rowstride;
        for (int row = 0; row < height; row++) {
            uint32* from = (uint32*) (source + (y + row) * source_stride) + x;
            uint8* to = target + row * target_stride;
            for (int column = 0; column < width; column++) {
                uint32 pixel = from[column];
                uint32 opacity = alpha ? pixel >> 24 : 255;
                uint32 red = (pixel >> 16) & 0xff;
                uint32 green = (pixel >> 8) & 0xff;
                uint32 blue = pixel & 0xff;
                if (opacity > 0 && opacity < 255) {
                    red = (red * 255 + opacity / 2) / opacity;
                    green = (green * 255 + opacity / 2) / opacity;
                    blue = (blue * 255 + opacity / 2) / opacity;
                }
                to[column * 4] = (uint8) red;
                to[column * 4 + 1] = (uint8) green;
                to[column * 4 + 2] = (uint8) blue;
                to[column * 4 + 3] = (uint8) opacity;
            }
        }
        return pixbuf;
    }
}
