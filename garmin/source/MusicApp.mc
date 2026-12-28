import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Media;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

// Keep in sync with PROTOCOL.md and android/.../GarminBridge.kt.
const CMD_REFRESH = 0;
const CMD_PLAY_PAUSE = 1;
const CMD_NEXT = 2;
const CMD_PREV = 3;
const CMD_VOL_UP = 4;
const CMD_VOL_DOWN = 5;
const CMD_NEXT_SOURCE = 6;

const LONG_PRESS_MS = 800; // hold time for leaving with Back
const DOUBLE_PRESS_MS = 350; // a second Start press within this switches source

var gDemo as Boolean = false; // demo build: sample state, no phone

// What the phone last told us.
class MusicState {
    var source as String = "Music";
    var artist as String = "";
    var title as String = "Waiting for phone...";  // until the first state arrives
    var playing as Boolean = false;
    var volume as Number = -1;
    // Watch-side: Up/Down press for volume (true) or skip (false). Kept in Storage, so it
    // survives leaving the app.
    var volumeMode as Boolean = false;
}

const MODE_KEY = "volumeMode";

function loadMode() as Boolean {
    var v = Application.Storage.getValue(MODE_KEY);
    return v instanceof Boolean ? v : false;
}

function saveMode(volume as Boolean) as Void {
    Application.Storage.setValue(MODE_KEY, volume);
}

// A music app that never plays anything on the watch: it offers no content, so the system never
// enters its own player and the music hot key always opens our "playback configuration" view,
// which is the phone remote.
class MusicApp extends Application.AudioContentProviderApp {
    var state as MusicState = new MusicState();

    function initialize() {
        AudioContentProviderApp.initialize();
        gDemo = applyDemo(state);
        state.volumeMode = loadMode();
    }

    function getContentDelegate(args as Application.PersistableType) as Media.ContentDelegate {
        return new NoContent();
    }

    function getPlaybackConfigurationView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return getInitialView();
    }

    function getSyncConfigurationView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return getInitialView();  // nothing to sync; show the remote anyway
    }

    function onStart(params as Dictionary?) as Void {
        Communications.registerForPhoneAppMessages(method(:onPhone));
        if (System.getDeviceSettings().phoneConnected) { sendCommand(CMD_REFRESH); }
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var view = new MusicView(state);
        return [view, new MusicDelegate(state)];
    }

    // Phone -> watch: a dictionary with any subset of the state keys (see PROTOCOL.md).
    function onPhone(msg as Communications.PhoneAppMessage) as Void {
        if (!(msg.data instanceof Dictionary)) { return; }
        var d = msg.data as Dictionary<String, Object?>;
        var v = d["title"];
        if (v != null) { state.title = v.toString(); }
        v = d["artist"];
        if (v != null) { state.artist = v.toString(); }
        v = d["source"];
        if (v != null) { state.source = v.toString(); }
        v = d["playing"];
        if (v instanceof Boolean) { state.playing = v; } else if (v instanceof Number) { state.playing = v != 0; }
        v = d["volume"];
        if (v instanceof Number) { state.volume = v; }
        WatchUi.requestUpdate();
    }
}

class NoContent extends Media.ContentDelegate {
    function initialize() { ContentDelegate.initialize(); }
    function getContentIterator() as Media.ContentIterator or Null { return new EmptyPlaylist(); }
    function resetContentIterator() as Media.ContentIterator or Null { return new EmptyPlaylist(); }
}

// The system needs an iterator to ask; ours never has a track.
class EmptyPlaylist extends Media.ContentIterator {
    function initialize() { ContentIterator.initialize(); }
    function canSkip() as Boolean { return false; }
    function get() as Media.Content or Null { return null; }
    function getPlaybackProfile() as Media.PlaybackProfile or Null { return new Media.PlaybackProfile(); }
    function next() as Media.Content or Null { return null; }
    function peekNext() as Media.Content or Null { return null; }
    function peekPrevious() as Media.Content or Null { return null; }
    function previous() as Media.Content or Null { return null; }
    function repeatMode() as Media.RepeatMode or Null { return Media.REPEAT_MODE_OFF; }
    function shuffling() as Boolean { return false; }
}

class CommandListener extends Communications.ConnectionListener {
    function initialize() { ConnectionListener.initialize(); }
    function onComplete() as Void {}
    function onError() as Void {}
}

function sendCommand(cmd as Number) as Void {
    if (gDemo) { return; }
    Communications.transmit(cmd, null, new CommandListener());
}

// Brief tick confirming a mode switch or a source switch.
function buzz() as Void {
    if (Attention has :vibrate) {
        Attention.vibrate([new Attention.VibeProfile(50, 40)]);
    }
}
