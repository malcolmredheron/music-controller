import Toybox.Lang;

// Sample state for simulator screenshots: built by monkey-demo.jungle only.
// Returns whether this is a demo build (which then doesn't talk to the phone).
(:demo)
function applyDemo(s as MusicState) as Boolean {
    s.source = "Spotify";
    s.artist = "Khruangbin";
    s.title = "Maria También (Live at the Royal Albert Hall)";
    s.playing = true;
    return true;
}

(:nodemo)
function applyDemo(s as MusicState) as Boolean { return false; }
