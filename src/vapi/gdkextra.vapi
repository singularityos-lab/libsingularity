[CCode (cheader_filename = "sit/sit.h")]
namespace GdkExtra {
    [CCode (cname = "SitMemoryTextureBuilder", type_id = "sit_memory_texture_builder_get_type ()")]
    public class MemoryTextureBuilder : GLib.Object {
        [CCode (cname = "sit_memory_texture_builder_new", has_construct_function = false)]
        public MemoryTextureBuilder ();
        [CCode (cname = "sit_memory_texture_builder_set_bytes")]
        public void set_bytes (GLib.Bytes bytes);
        [CCode (cname = "sit_memory_texture_builder_set_format")]
        public void set_format (Sit.MemoryFormat format);
        [CCode (cname = "sit_memory_texture_builder_set_width")]
        public void set_width (int width);
        [CCode (cname = "sit_memory_texture_builder_set_height")]
        public void set_height (int height);
        [CCode (cname = "sit_memory_texture_builder_set_stride")]
        public void set_stride (size_t stride);
        [CCode (cname = "sit_memory_texture_builder_set_update_texture")]
        public void set_update_texture (Sit.Texture? texture);
        [CCode (cname = "sit_memory_texture_builder_set_update_region")]
        public void set_update_region (Cairo.Region? region);
        [CCode (cname = "sit_memory_texture_builder_build")]
        public Sit.Texture build ();
    }

    [CCode (cname = "sit_drag_icon_get_for_drag")]
    public static unowned Sit.Widget drag_icon_for_drag (Sit.DragOperation drag);
}
