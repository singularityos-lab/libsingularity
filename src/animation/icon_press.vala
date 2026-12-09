namespace Singularity.Animation {

    public delegate Sit.Image? PressedIcon();
    public delegate MotionBin? PressedBin();

    public class IconPress : Object {
        public const double SQUASH = 0.12;

        private PressedBin find_bin;
        private PressedIcon icon;
        private MotionBin? held = null;

        private IconPress(owned PressedBin find_bin, owned PressedIcon icon) {
            this.find_bin = (owned) find_bin;
            this.icon = (owned) icon;
        }

        public static void attach(Sit.Widget target, owned PressedBin bin, owned PressedIcon icon) {
            var press = new IconPress((owned) bin, (owned) icon);
            var events = new Sit.EventControllerLegacy();
            events.propagation_phase = Sit.PropagationPhase.CAPTURE;
            events.event.connect((event) => {
                switch (event.get_event_type()) {
                    case Sit.EventType.BUTTON_PRESS:
                    case Sit.EventType.TOUCH_BEGIN:
                        press.down();
                        break;
                    case Sit.EventType.BUTTON_RELEASE:
                    case Sit.EventType.TOUCH_END:
                    case Sit.EventType.TOUCH_CANCEL:
                    case Sit.EventType.GRAB_BROKEN:
                        press.up();
                        break;
                    default:
                        break;
                }
                return false;
            });
            target.add_controller(events);
            target.set_data<IconPress>("singularity-icon-press", press);
        }

        private void down() {
            if (held != null || Singularity.Motion.reduced()) return;
            var image = icon();
            if (image != null && IconMotion.animated(image)) return;
            held = find_bin();
            if (held == null) return;
            Singularity.Motion.spring_to(held, "squash", SQUASH, Singularity.Motion.Spring.SNAPPY);
        }

        private void up() {
            if (held == null) return;
            var bin = held;
            held = null;
            Singularity.Motion.spring_to(bin, "squash", 0.0, Singularity.Motion.Spring.BOUNCY);
        }
    }
}
