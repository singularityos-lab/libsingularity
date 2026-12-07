namespace Singularity.Migration {

    [CCode (cname = "singularity_migration_text_history_available", cheader_filename = "migration/text_history.h")]
    internal extern bool text_history_available();
    [CCode (cname = "singularity_migration_save_buffer_history", cheader_filename = "migration/text_history.h")]
    internal extern Variant? save_buffer_history(Sit.TextBuffer buffer);
    [CCode (cname = "singularity_migration_restore_buffer_history", cheader_filename = "migration/text_history.h")]
    internal extern bool restore_buffer_history(Sit.TextBuffer buffer, Variant history);
    [CCode (cname = "singularity_migration_save_text_history", cheader_filename = "migration/text_history.h")]
    internal extern Variant? save_text_history(Sit.Text text);
    [CCode (cname = "singularity_migration_restore_text_history", cheader_filename = "migration/text_history.h")]
    internal extern bool restore_text_history(Sit.Text text, Variant history);

    public interface Stateful : Sit.Widget {
        public abstract Variant? save_widget_state();
        public abstract void restore_widget_state(Variant state);
    }

    public class WidgetState : Object {
        public const string TYPE = "a{sa{sv}}";

        private Gee.ArrayList<string> missing_paths = new Gee.ArrayList<string>();
        private Gee.ArrayList<string> adapted_paths = new Gee.ArrayList<string>();
        private Gee.ArrayList<string> unsupported_paths = new Gee.ArrayList<string>();
        private Gee.HashMap<Sit.ScrolledWindow, Variant> pending_scroll = new Gee.HashMap<Sit.ScrolledWindow, Variant>();
        private Gee.ArrayList<Sit.Popover> pending_popovers = new Gee.ArrayList<Sit.Popover>();
        private weak Sit.Window? focus_window = null;
        private string? pending_focus = null;
        private Variant? pending_focus_state = null;
        private Gee.HashSet<Sit.TextBuffer> seen_buffers = new Gee.HashSet<Sit.TextBuffer>();

        public string[] adapted {
            owned get { return adapted_paths.to_array(); }
        }

        public string[] missing {
            owned get { return missing_paths.to_array(); }
        }

        public string[] unsupported {
            owned get { return unsupported_paths.to_array(); }
        }

        public static string segment(Sit.Widget widget) {
            string type = widget.get_type().name();
            string name = widget.get_name();
            bool named = name != null && name != "" && name != type;
            int index = 0;
            for (var s = widget.get_prev_sibling(); s != null; s = s.get_prev_sibling()) {
                if (named ? s.get_name() == name : (s.get_type() == widget.get_type() && !own_name(s))) index++;
            }
            return named ? "@%s#%d".printf(name, index) : "%s#%d".printf(type, index);
        }

        private static bool own_name(Sit.Widget w) {
            string n = w.get_name();
            return n != null && n != "" && n != w.get_type().name();
        }

        private static bool virtual_rows(Sit.Widget widget) {
            return widget is Sit.ListView || widget is Sit.GridView || widget is Sit.ColumnView;
        }

        public static string? path_of(Sit.Widget root, Sit.Widget? widget) {
            if (widget == null) return null;
            string[] parts = {};
            for (Sit.Widget? w = widget; w != null && w != root; w = w.get_parent()) parts += segment(w);
            string path = "";
            for (int i = parts.length - 1; i >= 0; i--) path += "/" + parts[i];
            return path == "" ? "/" : path;
        }

        public Variant capture(Sit.Window window) {
            var all = new VariantBuilder(new VariantType(TYPE));
            seen_buffers.clear();
            walk(window, "", (widget, path) => {
                var dict = new VariantDict();
                if (capture_widget(widget, dict, path)) {
                    if (live(widget)) dict.insert_value("live", new Variant.boolean(true));
                    all.add("{s@a{sv}}", path, dict.end());
                }
            });
            return all.end();
        }

        private static bool live(Sit.Widget widget) {
            for (Sit.Widget? w = widget; w != null; w = w.get_parent()) {
                if (w.get_data<bool>("singularity-migration-live")) return true;
            }
            return false;
        }

        private delegate void Visit(Sit.Widget widget, string path);

        private void walk(Sit.Widget widget, string path, Visit visit) {
            visit(widget, path == "" ? "/" : path);
            if (virtual_rows(widget)) return;
            for (var child = widget.get_first_child(); child != null; child = child.get_next_sibling()) {
                walk(child, path + "/" + segment(child), visit);
            }
        }

        private bool capture_widget(Sit.Widget widget, VariantDict d, string path) {
            bool any = false;
            if (widget is Stateful) {
                var s = ((Stateful) widget).save_widget_state();
                if (s != null) {
                    d.insert_value("stateful", s);
                    any = true;
                }
            }
            if (widget is Sit.Window) {
                var w = (Sit.Window) widget;
                int dw, dh;
                w.get_default_size(out dw, out dh);
                d.insert_value("width", new Variant.int32(w.get_width() > 0 ? w.get_width() : dw));
                d.insert_value("height", new Variant.int32(w.get_height() > 0 ? w.get_height() : dh));
                d.insert_value("maximized", new Variant.boolean(w.maximized));
                d.insert_value("fullscreened", new Variant.boolean(w.fullscreened));
                d.insert_value("focus-visible", new Variant.boolean(w.focus_visible));
                d.insert_value("form-factor", new Variant.string(FormFactor.get_default().kind.to_id()));
                var focused = w.get_focus();
                string? focus = focused != null && focused.is_drawable() ? path_of(w, focused) : null;
                if (focus != null) d.insert_value("focus", new Variant.string(focus));
                any = true;
            }
            if (widget is Sit.TextView && !(widget is Stateful)) {
                var buffer = ((Sit.TextView) widget).buffer;
                if (seen_buffers.add(buffer)) any |= capture_buffer(buffer, d, path);
            } else if (widget is Sit.Label && ((Sit.Label) widget).selectable) {
                int start, end;
                bool selected = ((Sit.Label) widget).get_selection_bounds(out start, out end);
                d.insert_value("selection", new Variant("(bii)", selected, start, end));
                any = true;
            } else if (widget is Sit.Text) {
                var t = (Sit.Text) widget;
                int start, end;
                bool selected = t.get_selection_bounds(out start, out end);
                d.insert_value("text", new Variant.string(t.get_text()));
                d.insert_value("position", new Variant.int32(t.get_position()));
                d.insert_value("selection", new Variant("(bii)", selected, start, end));
                if (t.enable_undo) {
                    var history = save_text_history(t);
                    if (history != null) d.insert_value("history", history);
                    else unsupported_paths.add(path);
                }
                any = true;
            }
            if (widget is Sit.ScrolledWindow) {
                var sw = (Sit.ScrolledWindow) widget;
                d.insert_value("scroll", new Variant("(dd)", sw.hadjustment.value, sw.vadjustment.value));
                any = true;
            } else if (widget is Sit.Range && widget.get_ancestor(typeof(Sit.Scrollbar)) == null) {
                d.insert_value("value", new Variant.double(((Sit.Range) widget).get_value()));
                any = true;
            }
            if (widget is Sit.SpinButton) {
                d.insert_value("value", new Variant.double(((Sit.SpinButton) widget).value));
                any = true;
            }
            if (widget is Sit.CheckButton) {
                d.insert_value("active", new Variant.boolean(((Sit.CheckButton) widget).active));
                any = true;
            } else if (widget is Sit.ToggleButton) {
                d.insert_value("active", new Variant.boolean(((Sit.ToggleButton) widget).active));
                any = true;
            } else if (widget is Sit.Switch) {
                d.insert_value("active", new Variant.boolean(((Sit.Switch) widget).active));
                any = true;
            }
            if (widget is Sit.DropDown) {
                d.insert_value("selected", new Variant.uint32(((Sit.DropDown) widget).selected));
                any = true;
            }
            if (widget is Sit.Stack) {
                var st = (Sit.Stack) widget;
                if (st.visible_child_name != null) d.insert_value("child", new Variant.string(st.visible_child_name));
                any = true;
            }
            if (widget is Sit.Notebook) {
                d.insert_value("page", new Variant.int32(((Sit.Notebook) widget).page));
                any = true;
            }
            if (widget is Sit.Paned) {
                d.insert_value("position", new Variant.int32(((Sit.Paned) widget).position));
                any = true;
            }
            if (widget is Sit.Expander) {
                d.insert_value("expanded", new Variant.boolean(((Sit.Expander) widget).expanded));
                any = true;
            }
            if (widget is Sit.Revealer) {
                d.insert_value("reveal", new Variant.boolean(((Sit.Revealer) widget).reveal_child));
                any = true;
            }
            if (widget is Sit.SearchBar) {
                d.insert_value("search", new Variant.boolean(((Sit.SearchBar) widget).search_mode_enabled));
                any = true;
            }
            if (widget is Sit.Popover) {
                d.insert_value("open", new Variant.boolean(widget.visible));
                any = true;
            }
            if (widget is Sit.Calendar) {
                var date = ((Sit.Calendar) widget).get_date();
                d.insert_value("date", new Variant("(iii)", date.get_year(), date.get_month(), date.get_day_of_month()));
                any = true;
            }
            if (widget is Sit.Video) {
                var stream = ((Sit.Video) widget).media_stream;
                if (stream != null) {
                    d.insert_value("media", new Variant("(xbdb)", stream.timestamp, stream.playing, stream.volume, stream.muted));
                    any = true;
                }
            }
            if (widget is Sit.ListBox) {
                d.insert_value("rows", selected_rows((Sit.ListBox) widget));
                any = true;
            } else if (widget is Sit.FlowBox) {
                d.insert_value("rows", selected_children((Sit.FlowBox) widget));
                any = true;
            }
            Sit.SelectionModel? model = selection_model(widget);
            if (model != null) {
                d.insert_value("selection", capture_selection(model));
                any = true;
            }
            if (widget is Sit.ColumnView) {
                d.insert_value("columns", capture_columns((Sit.ColumnView) widget));
                any = true;
            }
            return any;
        }

        private bool capture_buffer(Sit.TextBuffer buffer, VariantDict d, string path) {
            Sit.TextIter start, end, insert, bound;
            buffer.get_bounds(out start, out end);
            buffer.get_iter_at_mark(out insert, buffer.get_insert());
            buffer.get_iter_at_mark(out bound, buffer.get_selection_bound());
            d.insert_value("text", new Variant.string(buffer.get_text(start, end, true)));
            d.insert_value("cursor", new Variant("(ii)", insert.get_offset(), bound.get_offset()));
            d.insert_value("modified", new Variant.boolean(buffer.get_modified()));
            d.insert_value("tags", capture_tags(buffer));
            if (buffer.enable_undo) {
                var history = save_buffer_history(buffer);
                if (history != null) d.insert_value("history", history);
                else unsupported_paths.add(path);
            }
            return true;
        }

        private static Variant capture_tags(Sit.TextBuffer buffer) {
            var tags = new VariantBuilder(new VariantType("a(sii)"));
            var named = new Gee.ArrayList<Sit.TextTag>();
            buffer.tag_table.foreach((tag) => {
                if (tag.name != null) named.add(tag);
            });
            named.sort((a, b) => strcmp(a.name, b.name));
            foreach (var tag in named) {
                Sit.TextIter iter;
                buffer.get_start_iter(out iter);
                if (!iter.starts_tag(tag) && !iter.forward_to_tag_toggle(tag)) continue;
                while (true) {
                    if (!iter.starts_tag(tag)) {
                        if (!iter.forward_to_tag_toggle(tag)) break;
                        continue;
                    }
                    int from = iter.get_offset();
                    if (!iter.forward_to_tag_toggle(tag)) {
                        Sit.TextIter last;
                        buffer.get_end_iter(out last);
                        tags.add("(sii)", tag.name, from, last.get_offset());
                        break;
                    }
                    tags.add("(sii)", tag.name, from, iter.get_offset());
                }
            }
            return tags.end();
        }

        private static Sit.SelectionModel? selection_model(Sit.Widget widget) {
            if (widget is Sit.ListView) return ((Sit.ListView) widget).model;
            if (widget is Sit.GridView) return ((Sit.GridView) widget).model;
            if (widget is Sit.ColumnView) return ((Sit.ColumnView) widget).model;
            return null;
        }

        private static Variant capture_selection(Sit.SelectionModel model) {
            var positions = new VariantBuilder(new VariantType("au"));
            var chosen = model.get_selection();
            uint n = (uint) chosen.get_size();
            for (uint i = 0; i < n; i++) positions.add("u", chosen.get_nth(i));
            return new Variant.tuple({ new Variant.uint32(model.get_n_items()), positions.end() });
        }

        private static Variant capture_columns(Sit.ColumnView view) {
            var order = new VariantBuilder(new VariantType("a(sbi)"));
            var columns = view.columns;
            for (uint i = 0; i < columns.get_n_items(); i++) {
                var c = (Sit.ColumnViewColumn) columns.get_item(i);
                order.add("(sbi)", c.id ?? c.title ?? "", c.visible, c.fixed_width);
            }
            string sort_id = "";
            int sort_order = 0;
            var sorter = view.sorter as Sit.ColumnViewSorter;
            if (sorter != null && sorter.primary_sort_column != null) {
                sort_id = sorter.primary_sort_column.id ?? sorter.primary_sort_column.title ?? "";
                sort_order = (int) sorter.primary_sort_order;
            }
            return new Variant.tuple({ order.end(), new Variant.string(sort_id), new Variant.int32(sort_order) });
        }

        private static Variant selected_rows(Sit.ListBox box) {
            var rows = new VariantBuilder(new VariantType("ai"));
            foreach (var row in box.get_selected_rows()) rows.add("i", row.get_index());
            return rows.end();
        }

        private static Variant selected_children(Sit.FlowBox box) {
            var rows = new VariantBuilder(new VariantType("ai"));
            foreach (var child in box.get_selected_children()) rows.add("i", child.get_index());
            return rows.end();
        }

        private static bool same_rows(Variant current, int[] wanted) {
            var have = new Gee.TreeSet<int>();
            foreach (var i in (int[]) current) have.add(i);
            var want = new Gee.TreeSet<int>();
            foreach (var i in wanted) want.add(i);
            return have.size == want.size && have.contains_all(want);
        }

        public void apply(Sit.Window window, Variant state) {
            missing_paths.clear();
            adapted_paths.clear();
            var wanted = new Gee.HashMap<string, Variant>();
            var iter = state.iterator();
            string path;
            Variant dict;
            while (iter.next("{s@a{sv}}", out path, out dict)) wanted[path] = dict;
            var found = new Gee.HashSet<string>();
            bool same_form = true;
            var root = wanted["/"];
            if (root != null) {
                var form = new VariantDict(root).lookup_value("form-factor", VariantType.STRING);
                same_form = form == null || form.get_string() == FormFactor.get_default().kind.to_id();
            }
            string? focus = null;
            Variant? focus_visible = null;
            walk(window, "", (widget, p) => {
                var d = wanted[p];
                if (d == null) return;
                found.add(p);
                var lookup = new VariantDict(d);
                if (widget is Sit.Window) {
                    var f = lookup.lookup_value("focus", VariantType.STRING);
                    if (f != null) focus = f.get_string();
                    focus_visible = lookup.lookup_value("focus-visible", VariantType.BOOLEAN);
                }
                apply_widget(widget, lookup);
            });
            foreach (var p in wanted.keys) {
                if (found.contains(p)) continue;
                if (same_form) missing_paths.add(p);
                else adapted_paths.add(p);
            }
            pending_focus = null;
            pending_focus_state = null;
            focus_window = null;
            if (focus != null) {
                if (!grab_path(window, focus, wanted[focus])) {
                    focus_window = window;
                    pending_focus = focus;
                    pending_focus_state = wanted[focus];
                }
            } else if (focus_visible != null) {
                window.set_focus(null);
            }
            if (focus_visible != null) window.focus_visible = focus_visible.get_boolean();
        }

        private bool grab_path(Sit.Window window, string focus, Variant? state) {
            bool grabbed = false;
            walk(window, "", (widget, p) => {
                if (grabbed || p != focus || !widget.get_mapped()) return;
                grabbed = widget.grab_focus();
                if (grabbed && state != null) apply_text_selection(widget, new VariantDict(state));
            });
            return grabbed;
        }

        private static void apply_text_selection(Sit.Widget widget, VariantDict d) {
            var v = d.lookup_value("selection", new VariantType("(bii)"));
            bool selected = false;
            int start = 0, end = 0;
            if (v != null) v.get("(bii)", out selected, out start, out end);
            if (widget is Sit.Label) {
                if (v != null) ((Sit.Label) widget).select_region(start, end);
            } else if (widget is Sit.Text) {
                var t = (Sit.Text) widget;
                var position = d.lookup_value("position", VariantType.INT32);
                if (selected) t.select_region(start, end);
                else if (position != null) t.set_position(position.get_int32());
            }
        }

        public bool settle() {
            bool done = true;
            foreach (var entry in pending_scroll.entries.to_array()) {
                double h, v;
                entry.value.get("(dd)", out h, out v);
                var sw = entry.key;
                bool ok = reach(sw.hadjustment, h) & reach(sw.vadjustment, v);
                if (ok) pending_scroll.unset(entry.key);
                else done = false;
            }
            if (done) {
                foreach (var p in pending_popovers) p.popup();
                pending_popovers.clear();
            }
            if (pending_focus != null) {
                if (focus_window == null || grab_path(focus_window, pending_focus, pending_focus_state)) {
                    pending_focus = null;
                    pending_focus_state = null;
                    focus_window = null;
                } else {
                    done = false;
                }
            }
            return done;
        }

        private static bool reach(Sit.Adjustment a, double value) {
            if (value > a.upper - a.page_size + 0.5 && a.upper > 0) {
                a.value = a.upper - a.page_size;
                return false;
            }
            a.value = value;
            return Math.fabs(a.value - value) < 0.5;
        }

        private void apply_widget(Sit.Widget widget, VariantDict d) {
            Variant? v;
            if (widget is Sit.Window) {
                var w = (Sit.Window) widget;
                int width = (int) (d.lookup_value("width", VariantType.INT32) ?? new Variant.int32(-1)).get_int32();
                int height = (int) (d.lookup_value("height", VariantType.INT32) ?? new Variant.int32(-1)).get_int32();
                if (width > 0 && height > 0) w.set_default_size(width, height);
                v = d.lookup_value("maximized", VariantType.BOOLEAN);
                if (v != null && v.get_boolean()) w.maximize();
                v = d.lookup_value("fullscreened", VariantType.BOOLEAN);
                if (v != null && v.get_boolean()) w.fullscreen();
            }
            if (widget is Sit.TextView && !(widget is Stateful)) {
                apply_buffer(((Sit.TextView) widget).buffer, d);
            } else if (widget is Sit.Text) {
                var t = (Sit.Text) widget;
                v = d.lookup_value("text", VariantType.STRING);
                if (v != null && t.get_text() != v.get_string()) t.set_text(v.get_string());
                v = d.lookup_value("history", null);
                if (v != null) restore_text_history(t, v);
            }
            apply_text_selection(widget, d);
            v = d.lookup_value("scroll", new VariantType("(dd)"));
            if (v != null && widget is Sit.ScrolledWindow) pending_scroll[(Sit.ScrolledWindow) widget] = v;
            v = d.lookup_value("value", VariantType.DOUBLE);
            if (v != null) {
                if (widget is Sit.SpinButton) ((Sit.SpinButton) widget).value = v.get_double();
                else if (widget is Sit.Range && widget.get_ancestor(typeof(Sit.Scrollbar)) == null) ((Sit.Range) widget).set_value(v.get_double());
            }
            v = d.lookup_value("active", VariantType.BOOLEAN);
            if (v != null) {
                if (widget is Sit.CheckButton) ((Sit.CheckButton) widget).active = v.get_boolean();
                else if (widget is Sit.ToggleButton) ((Sit.ToggleButton) widget).active = v.get_boolean();
                else if (widget is Sit.Switch) ((Sit.Switch) widget).active = v.get_boolean();
            }
            v = d.lookup_value("selected", VariantType.UINT32);
            if (v != null && widget is Sit.DropDown) ((Sit.DropDown) widget).selected = v.get_uint32();
            v = d.lookup_value("child", VariantType.STRING);
            if (v != null && widget is Sit.Stack) {
                var st = (Sit.Stack) widget;
                if (st.get_child_by_name(v.get_string()) != null) st.set_visible_child_full(v.get_string(), Sit.StackTransitionType.NONE);
            }
            v = d.lookup_value("page", VariantType.INT32);
            if (v != null && widget is Sit.Notebook) ((Sit.Notebook) widget).page = v.get_int32();
            v = d.lookup_value("position", VariantType.INT32);
            if (v != null && widget is Sit.Paned) ((Sit.Paned) widget).position = v.get_int32();
            v = d.lookup_value("expanded", VariantType.BOOLEAN);
            if (v != null && widget is Sit.Expander) ((Sit.Expander) widget).expanded = v.get_boolean();
            v = d.lookup_value("reveal", VariantType.BOOLEAN);
            if (v != null && widget is Sit.Revealer) {
                var r = (Sit.Revealer) widget;
                var kind = r.transition_type;
                r.transition_type = Sit.RevealerTransitionType.NONE;
                r.reveal_child = v.get_boolean();
                r.transition_type = kind;
            }
            v = d.lookup_value("search", VariantType.BOOLEAN);
            if (v != null && widget is Sit.SearchBar) ((Sit.SearchBar) widget).search_mode_enabled = v.get_boolean();
            v = d.lookup_value("open", VariantType.BOOLEAN);
            if (v != null && v.get_boolean() && widget is Sit.Popover) pending_popovers.add((Sit.Popover) widget);
            v = d.lookup_value("date", new VariantType("(iii)"));
            if (v != null && widget is Sit.Calendar) {
                int y, m, day;
                v.get("(iii)", out y, out m, out day);
                ((Sit.Calendar) widget).select_day(new DateTime.local(y, m, day, 0, 0, 0));
            }
            v = d.lookup_value("media", new VariantType("(xbdb)"));
            if (v != null && widget is Sit.Video) apply_media(((Sit.Video) widget).media_stream, v);
            v = d.lookup_value("rows", new VariantType("ai"));
            if (v != null) {
                int[] wanted_rows = (int[]) v;
                if (widget is Sit.ListBox) {
                    var box = (Sit.ListBox) widget;
                    if (!same_rows(selected_rows(box), wanted_rows)) {
                        box.unselect_all();
                        foreach (var i in wanted_rows) {
                            var row = box.get_row_at_index(i);
                            if (row != null) box.select_row(row);
                        }
                    }
                } else if (widget is Sit.FlowBox) {
                    var box = (Sit.FlowBox) widget;
                    if (!same_rows(selected_children(box), wanted_rows)) {
                        box.unselect_all();
                        foreach (var i in wanted_rows) {
                            var child = box.get_child_at_index(i);
                            if (child != null) box.select_child(child);
                        }
                    }
                }
            }
            v = d.lookup_value("columns", new VariantType("(a(sbi)si)"));
            if (v != null && widget is Sit.ColumnView) apply_columns((Sit.ColumnView) widget, v);
            v = d.lookup_value("selection", new VariantType("(uau)"));
            Sit.SelectionModel? model = selection_model(widget);
            if (v != null && model != null) apply_selection(model, v);
            v = d.lookup_value("stateful", null);
            if (v != null && widget is Stateful) ((Stateful) widget).restore_widget_state(v);
        }

        private static void apply_buffer(Sit.TextBuffer buffer, VariantDict d) {
            var text = d.lookup_value("text", VariantType.STRING);
            if (text != null) {
                Sit.TextIter start, end;
                buffer.get_bounds(out start, out end);
                if (buffer.get_text(start, end, true) != text.get_string()) {
                    buffer.begin_irreversible_action();
                    buffer.set_text(text.get_string());
                    buffer.end_irreversible_action();
                }
            }
            var tags = d.lookup_value("tags", new VariantType("a(sii)"));
            if (tags != null) {
                Sit.TextIter start, end;
                buffer.get_bounds(out start, out end);
                var names = new Gee.HashSet<string>();
                var it = tags.iterator();
                string name;
                int from, to;
                while (it.next("(sii)", out name, out from, out to)) names.add(name);
                buffer.tag_table.foreach((tag) => {
                    if (tag.name != null) buffer.remove_tag(tag, start, end);
                });
                it = tags.iterator();
                while (it.next("(sii)", out name, out from, out to)) {
                    if (buffer.tag_table.lookup(name) == null) continue;
                    Sit.TextIter a, b;
                    buffer.get_iter_at_offset(out a, from);
                    buffer.get_iter_at_offset(out b, to);
                    buffer.apply_tag_by_name(name, a, b);
                }
            }
            var modified = d.lookup_value("modified", VariantType.BOOLEAN);
            if (modified != null) buffer.set_modified(modified.get_boolean());
            var history = d.lookup_value("history", null);
            if (history != null) restore_buffer_history(buffer, history);
            var cursor = d.lookup_value("cursor", new VariantType("(ii)"));
            if (cursor != null) {
                int insert, bound;
                cursor.get("(ii)", out insert, out bound);
                Sit.TextIter a, b;
                buffer.get_iter_at_offset(out a, insert);
                buffer.get_iter_at_offset(out b, bound);
                buffer.select_range(a, b);
            }
        }

        private static void apply_media(Sit.MediaStream? stream, Variant v) {
            if (stream == null) return;
            int64 timestamp;
            bool playing, muted;
            double volume;
            v.get("(xbdb)", out timestamp, out playing, out volume, out muted);
            stream.volume = volume;
            stream.muted = muted;
            if (stream.prepared) {
                stream.seek(timestamp);
                stream.playing = playing;
                return;
            }
            ulong id = 0;
            id = stream.notify["prepared"].connect(() => {
                if (!stream.prepared) return;
                stream.disconnect(id);
                stream.seek(timestamp);
                stream.playing = playing;
            });
        }

        private static void apply_selection(Sit.SelectionModel model, Variant v) {
            uint n;
            VariantIter positions;
            v.get("(uau)", out n, out positions);
            var wanted = new Sit.Bitset.empty();
            uint p;
            while (positions.next("u", out p)) {
                if (p < model.get_n_items()) wanted.add(p);
            }
            if (model is Sit.SingleSelection) {
                ((Sit.SingleSelection) model).selected = wanted.is_empty() ? Sit.INVALID_LIST_POSITION : wanted.get_minimum();
                return;
            }
            var mask = new Sit.Bitset.range(0, model.get_n_items());
            model.set_selection(wanted, mask);
        }

        private static void apply_columns(Sit.ColumnView view, Variant v) {
            VariantIter order;
            string sort_id;
            int sort_order;
            v.get("(a(sbi)si)", out order, out sort_id, out sort_order);
            string id;
            bool visible;
            int width;
            uint position = 0;
            while (order.next("(sbi)", out id, out visible, out width)) {
                var columns = view.columns;
                for (uint i = 0; i < columns.get_n_items(); i++) {
                    var c = (Sit.ColumnViewColumn) columns.get_item(i);
                    if ((c.id ?? c.title ?? "") != id) continue;
                    c.visible = visible;
                    c.fixed_width = width;
                    if (i != position) view.insert_column(position, c);
                    break;
                }
                position++;
            }
            if (sort_id == "") return;
            var columns = view.columns;
            for (uint i = 0; i < columns.get_n_items(); i++) {
                var c = (Sit.ColumnViewColumn) columns.get_item(i);
                if ((c.id ?? c.title ?? "") == sort_id) {
                    view.sort_by_column(c, (Sit.SortType) sort_order);
                    break;
                }
            }
        }
    }
}
