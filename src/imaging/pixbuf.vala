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
}
