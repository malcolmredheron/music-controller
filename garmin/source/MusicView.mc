import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Top: app, artist, track, each bigger than the last. Below: a large clock.
// Button icons sit next to the buttons they belong to.
// Black: cheapest on the AMOLED screen.
const BACKGROUND = Graphics.COLOR_BLACK;

class MusicView extends WatchUi.View {
    private var _state as MusicState;
    private var _held as Number? = null;  // key whose long-press (volume) is held
    private var _clockTimer as Timer.Timer = new Timer.Timer();

    // Button positions on the bezel, as angles in degrees anticlockwise from 3 o'clock
    // (Forerunner 965: Start at 2 o'clock, Up at 9, Down at 8).
    private const ANGLE_START = 25;
    private const ANGLE_UP = 180;
    private const ANGLE_DOWN = 210;

    function initialize(state as MusicState) {
        View.initialize();
        _state = state;
    }

    function onShow() as Void {
        _clockTimer.start(method(:onClock), 1000, true);
    }

    function onHide() as Void {
        _clockTimer.stop();
    }

    function onClock() as Void {
        WatchUi.requestUpdate();
    }

    function setHeld(key as Number?) as Void {
        _held = key;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(BACKGROUND, BACKGROUND);
        dc.clear();

        // Text column: narrow enough to clear the Start icon on the right.
        var textW = w * 66 / 100;
        var y = h * 13 / 100;
        var center = Graphics.TEXT_JUSTIFY_CENTER;

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        y = drawFitted(dc, cx, y, _state.source, Graphics.FONT_XTINY, textW, 1);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        y = drawFitted(dc, cx, y, _state.artist, Graphics.FONT_TINY, textW, 1);
        var titleTop = y;
        drawFitted(dc, cx, y, _state.title, Graphics.FONT_MEDIUM, textW, 2);
        y = titleTop + 2 * dc.getFontHeight(Graphics.FONT_MEDIUM);  // reserve two lines

        // Clock: the largest number font that fits between the Down icon and the right edge.
        var t = System.getClockTime();
        var clock = t.hour.format("%02d") + ":" + t.min.format("%02d");  // 24-hour
        var fonts = [Graphics.FONT_NUMBER_THAI_HOT, Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM];
        var font = fonts[fonts.size() - 1];
        for (var i = 0; i < fonts.size(); i++) {
            if (dc.getTextWidthInPixels(clock, fonts[i]) <= w * 64 / 100) { font = fonts[i]; break; }
        }
        var bottom = h;  // number fonts carry blank space below the digits
        var clockY = y + (bottom - y - dc.getFontHeight(font)) / 2;
        dc.drawText(cx, clockY, font, clock, center);

        drawIcons(dc, w, h);
    }

    // Draw text wrapped/truncated to maxLines lines of width maxW; returns the y below it.
    private function drawFitted(dc as Graphics.Dc, x as Number, y as Number, text as String,
            font as Graphics.FontType, maxW as Number, maxLines as Number) as Number {
        var lineH = dc.getFontHeight(font);
        if (text.length() > 0) {
            var fitted = Graphics.fitTextToArea(text, font, maxW, lineH * maxLines + lineH / 2, true);
            if (fitted != null) {
                dc.drawText(x, y, font, fitted, Graphics.TEXT_JUSTIFY_CENTER);
            }
        }
        return y + lineH;
    }

    // Icon centre on the bezel at the given angle.
    private function at(w as Number, h as Number, deg as Number) as [Number, Number] {
        var r = w / 2 - w * 9 / 100;
        var a = Math.toRadians(deg);
        return [(w / 2 + r * Math.cos(a)).toNumber(), (h / 2 - r * Math.sin(a)).toNumber()];
    }

    private function drawIcons(dc as Graphics.Dc, w as Number, h as Number) as Void {
        var u = w / 24;  // icon unit: half the icon height
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);

        // Start: play/pause, showing the action a press performs.
        var p = at(w, h, ANGLE_START);
        if (_state.playing) {
            dc.fillRectangle(p[0] - u * 3 / 4, p[1] - u, u / 2, 2 * u);
            dc.fillRectangle(p[0] + u / 4, p[1] - u, u / 2, 2 * u);
        } else {
            tri(dc, p[0], p[1], 1, u);
        }

        // Up: previous, or louder while held.
        p = at(w, h, ANGLE_UP);
        if (_held == WatchUi.KEY_UP) {
            speaker(dc, p[0], p[1], u, true);
        } else {
            dc.fillRectangle(p[0] - u * 3 / 4, p[1] - u * 3 / 4, u / 4 + 1, u * 3 / 2);
            tri(dc, p[0] + u / 8, p[1], -1, u * 3 / 4);
        }

        // Down: next, or quieter while held.
        p = at(w, h, ANGLE_DOWN);
        if (_held == WatchUi.KEY_DOWN) {
            speaker(dc, p[0], p[1], u, false);
        } else {
            tri(dc, p[0] - u / 8, p[1], 1, u * 3 / 4);
            dc.fillRectangle(p[0] + u / 2, p[1] - u * 3 / 4, u / 4 + 1, u * 3 / 2);
        }
    }

    // Filled triangle pointing right (dir=1) or left (dir=-1), centred on (cx, cy), half-height hh.
    private function tri(dc as Graphics.Dc, cx as Number, cy as Number, dir as Number, hh as Number) as Void {
        var half = hh * 7 / 8;
        dc.fillPolygon([[cx - dir * half, cy - hh], [cx - dir * half, cy + hh], [cx + dir * half, cy]]);
    }

    // Speaker with a plus or minus to its right, centred on (cx, cy); about 2.4u wide, 2u tall.
    private function speaker(dc as Graphics.Dc, cx as Number, cy as Number, u as Number, plus as Boolean) as Void {
        var x = cx - u * 6 / 5;
        var s = u / 4 + 1;  // stroke
        dc.fillRectangle(x, cy - u * 2 / 5, u * 2 / 5, u * 4 / 5);  // magnet
        dc.fillPolygon([[x + u * 2 / 5, cy - u * 2 / 5], [x + u * 6 / 5, cy - u], [x + u * 6 / 5, cy + u], [x + u * 2 / 5, cy + u * 2 / 5]]);
        var sx = x + u * 8 / 5, sw = u * 4 / 5;  // the sign
        dc.fillRectangle(sx, cy - s / 2, sw, s);
        if (plus) { dc.fillRectangle(sx + sw / 2 - s / 2, cy - sw / 2, s, sw); }
    }
}
