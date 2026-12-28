import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Buttons (Forerunner 965):
//   Up / Down: previous / next in skip mode, volume up / down in volume mode.
//   Back: switch between skip mode and volume mode (remembered across uses of the app);
//         hold Back to leave the app (so does swiping right).
//   Start: play/pause; double-press Start = switch source.
// The light button (top left) never reaches an app on this watch, so Back switches modes.
// A press acts on release. Holding Up or Down is the same as pressing it.
// Holding Start does nothing here: it's the user's hot key for opening this app, and apps
// can't stop a hot key, so a hold of ours would fire alongside it.
class MusicDelegate extends WatchUi.InputDelegate {
    private var _state as MusicState;
    // Runs while Start or Back is held, until LONG_PRESS_MS makes it a hold.
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _key as Number? = null;  // key being pressed, until it is released
    private var _fired as Boolean = false; // its hold already fired
    // Runs between a Start press and play/pause, waiting for a second press.
    private var _startTimer as Timer.Timer = new Timer.Timer();
    private var _startPending as Boolean = false;

    function initialize(state as MusicState) {
        InputDelegate.initialize();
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
        if (key == WatchUi.KEY_ENTER || key == WatchUi.KEY_ESC) {
            _timer.start(method(:onHoldTimer), LONG_PRESS_MS, false);
        }
        return true;
    }

    function onKeyReleased(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        if (!handled(key)) { return false; }
        if (key == _key && !_fired) {
            _timer.stop();
            if (key == WatchUi.KEY_ENTER) { onStartPress(); }
            else if (key == WatchUi.KEY_ESC) { toggleMode(); }
            else if (_state.volumeMode) { sendCommand(key == WatchUi.KEY_UP ? CMD_VOL_UP : CMD_VOL_DOWN); }
            else { sendCommand(key == WatchUi.KEY_UP ? CMD_PREV : CMD_NEXT); }
        }
        _key = null;
        return true;
    }

    function onHoldTimer() as Void {
        var key = _key;
        if (key == null) { return; }
        _fired = true;
        if (key == WatchUi.KEY_ESC) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);  // the app's only view: this leaves the app
        }
        // Start: the hot key's; just don't count it as a press.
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

    // Swallow the behaviours the system derives from our keys: Back would leave the app, and
    // holding Up is MENU.
    function onKey(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        return key == WatchUi.KEY_MENU || handled(key);
    }
}
