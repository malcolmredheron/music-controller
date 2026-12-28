import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Buttons (Forerunner 965):
//   Up / Down: in skip mode, previous / next, and held, volume up / down;
//              in volume mode, volume up / down, and held, previous / next.
//   Back: switch between skip mode and volume mode (remembered across uses of the app);
//         hold Back to leave the app (so does swiping right).
//   Start: play/pause; double-press Start = switch source.
// The light button (top left) never reaches an app on this watch, so Back switches modes.
// A press acts on release; a hold acts once LONG_PRESS_MS has passed.
// Holding Start does nothing here: it's the user's hot key for opening this app, and apps
// can't stop a hot key, so a hold of ours would fire alongside it.
class MusicDelegate extends WatchUi.InputDelegate {
    private var _view as MusicView;
    private var _state as MusicState;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _key as Number? = null;  // key being held, until it fires or is released
    private var _fired as Boolean = false; // its long-press already fired
    // Clears the held icon even if a release never arrives (the simulator holds back
    // Up's release after a hold until the next press).
    private var _iconTimer as Timer.Timer = new Timer.Timer();
    // Runs between a Start press and play/pause, waiting for a second press.
    private var _startTimer as Timer.Timer = new Timer.Timer();
    private var _startPending as Boolean = false;

    function initialize(view as MusicView, state as MusicState) {
        InputDelegate.initialize();
        _view = view;
        _state = state;
    }

    private function handled(key as Number) as Boolean {
        return key == WatchUi.KEY_UP || key == WatchUi.KEY_DOWN || key == WatchUi.KEY_ENTER
            || key == WatchUi.KEY_ESC;
    }

    function onKeyPressed(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        if (!handled(key)) { return false; }
        _timer.stop();
        _key = key;
        _fired = false;
        _timer.start(method(:onHoldTimer), LONG_PRESS_MS, false);
        return true;
    }

    function onKeyReleased(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        if (!handled(key)) { return false; }
        if (key == _key && !_fired) {
            _timer.stop();
            if (key == WatchUi.KEY_ENTER) { onStartPress(); }
            else if (key == WatchUi.KEY_ESC) { toggleMode(); }
            else { upDown(key, _state.volumeMode); }
        }
        _key = null;
        _view.setHeld(null);
        return true;
    }

    function onHoldTimer() as Void {
        var key = _key;
        if (key == null) { return; }
        _fired = true;
        if (key == WatchUi.KEY_ENTER) { return; }  // the hot key's; just don't count it as a press
        if (key == WatchUi.KEY_ESC) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);  // the app's only view: this leaves the app
            return;
        }
        // A hold does what a press does in the other mode.
        upDown(key, !_state.volumeMode);
        _view.setHeld(key);  // the held action's icon while held
        _iconTimer.start(method(:onIconTimeout), 2000, false);
        buzz();
    }

    // Up or Down, as volume (volume) or skip (!volume).
    private function upDown(key as Number, volume as Boolean) as Void {
        if (volume) { sendCommand(key == WatchUi.KEY_UP ? CMD_VOL_UP : CMD_VOL_DOWN); }
        else { sendCommand(key == WatchUi.KEY_UP ? CMD_PREV : CMD_NEXT); }
    }

    private function toggleMode() as Void {
        _state.volumeMode = !_state.volumeMode;
        saveMode(_state.volumeMode);
        buzz();
        WatchUi.requestUpdate();
    }

    private function onStartPress() as Void {
        if (_startPending) {
            _startTimer.stop();
            _startPending = false;
            sendCommand(CMD_NEXT_SOURCE);
            buzz();
        } else {
            _startPending = true;
            _startTimer.start(method(:onStartTimer), DOUBLE_PRESS_MS, false);
        }
    }

    function onStartTimer() as Void {
        _startPending = false;
        sendCommand(CMD_PLAY_PAUSE);
    }

    function onIconTimeout() as Void {
        _view.setHeld(null);
    }

    // Swallow the behaviours the system derives from our keys (Back would leave the app).
    // Holding Up is MENU: if that arrives before our own timer, take it as Up's hold.
    function onKey(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        if (key == WatchUi.KEY_MENU) {
            if (_key == WatchUi.KEY_UP && !_fired) { _timer.stop(); onHoldTimer(); }
            return true;
        }
        return handled(key);
    }
}
