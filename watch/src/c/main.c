#include <pebble.h>

// Keep in sync with PROTOCOL.md and android/.../PebbleBridge.kt.
enum {
  CMD_REFRESH = 0, CMD_PLAY_PAUSE = 1, CMD_NEXT = 2, CMD_PREV = 3,
  CMD_VOL_UP = 4, CMD_VOL_DOWN = 5, CMD_NEXT_SOURCE = 6,
};

#define STR_LEN 64

static Window *s_window;
static TextLayer *s_source, *s_title, *s_artist, *s_time;
static char s_time_buf[12];
static char s_source_buf[STR_LEN], s_title_buf[STR_LEN], s_artist_buf[STR_LEN];
static bool s_playing;
static int s_volume_pct = -1;
static Layer *s_icons;
// Which button's long-press (volume) is currently held, if any.
static ButtonId s_held = BUTTON_ID_BACK;  // BACK = none

#define ICON_W 18
#define LONG_PRESS_MS 800  // hold time for volume and switch-source

static void send_cmd(uint8_t cmd) {
  DictionaryIterator *out;
  if (app_message_outbox_begin(&out) != APP_MSG_OK) return;
  dict_write_uint8(out, MESSAGE_KEY_COMMAND, cmd);
  app_message_outbox_send();
}

static void show_clock(struct tm *t) {
  strftime(s_time_buf, sizeof s_time_buf, "%H:%M", t);  // 24-hour
  text_layer_set_text(s_time, s_time_buf);
}

static void tick(struct tm *t, TimeUnits units) {
  show_clock(t);
}

static void inbox_received(DictionaryIterator *it, void *ctx) {
  Tuple *t;
  if ((t = dict_find(it, MESSAGE_KEY_TITLE))) {
    snprintf(s_title_buf, STR_LEN, "%s", t->value->cstring);
    text_layer_set_text(s_title, s_title_buf);
  }
  if ((t = dict_find(it, MESSAGE_KEY_ARTIST))) {
    snprintf(s_artist_buf, STR_LEN, "%s", t->value->cstring);
    text_layer_set_text(s_artist, s_artist_buf);
  }
  if ((t = dict_find(it, MESSAGE_KEY_SOURCE))) {
    snprintf(s_source_buf, STR_LEN, "%s", t->value->cstring);
    text_layer_set_text(s_source, s_source_buf);
  }
  if ((t = dict_find(it, MESSAGE_KEY_PLAYING))) s_playing = t->value->uint8 != 0;
  if ((t = dict_find(it, MESSAGE_KEY_VOLUME))) s_volume_pct = t->value->uint8;
  if (s_icons) layer_mark_dirty(s_icons);
}

// Draw a filled triangle pointing right (dir=1) or left (dir=-1), centred on (cx, cy).
static void tri(GContext *g, int cx, int cy, int dir, int h) {
  GPoint pts[3] = { {cx - dir * h / 2, cy - h}, {cx - dir * h / 2, cy + h}, {cx + dir * h / 2, cy} };
  GPathInfo info = { .num_points = 3, .points = pts };
  GPath *p = gpath_create(&info);
  gpath_draw_filled(g, p);
  gpath_destroy(p);
}

// Draw a speaker with a plus or minus to its right, centred on (cx, cy). 17 px wide.
static void speaker(GContext *g, int cx, int cy, bool plus) {
  int x = cx - 8;
  graphics_fill_rect(g, GRect(x, cy - 2, 3, 5), 0, GCornerNone);  // magnet
  GPoint pts[4] = { {x + 3, cy - 2}, {x + 8, cy - 7}, {x + 8, cy + 7}, {x + 3, cy + 2} };
  GPathInfo info = { .num_points = 4, .points = pts };
  GPath *p = gpath_create(&info);
  gpath_draw_filled(g, p);  // cone
  gpath_destroy(p);
  graphics_fill_rect(g, GRect(x + 11, cy - 1, 6, 2), 0, GCornerNone);
  if (plus) graphics_fill_rect(g, GRect(x + 13, cy - 3, 2, 6), 0, GCornerNone);
}

static void icons_update(Layer *l, GContext *g) {
  GRect b = layer_get_bounds(l);
  int cx = b.size.w / 2;
  int ys[3] = { b.size.h * 18 / 100, b.size.h / 2, b.size.h * 82 / 100 };
  graphics_context_set_fill_color(g, GColorWhite);

  // Top button (UP): previous, or louder while held.
  if (s_held == BUTTON_ID_UP) {
    speaker(g, cx, ys[0], true);
  } else {
    graphics_fill_rect(g, GRect(cx - 6, ys[0] - 6, 2, 12), 0, GCornerNone);
    tri(g, cx + 1, ys[0], -1, 6);
  }
  // Middle (SELECT): play/pause, showing the action a press performs.
  if (s_playing) {
    graphics_fill_rect(g, GRect(cx - 5, ys[1] - 6, 4, 12), 0, GCornerNone);
    graphics_fill_rect(g, GRect(cx + 1, ys[1] - 6, 4, 12), 0, GCornerNone);
  } else {
    tri(g, cx, ys[1], 1, 12);
  }
  // Bottom button (DOWN): next, or quieter while held.
  if (s_held == BUTTON_ID_DOWN) {
    speaker(g, cx, ys[2], false);
  } else {
    tri(g, cx - 1, ys[2], 1, 6);
    graphics_fill_rect(g, GRect(cx + 4, ys[2] - 6, 2, 12), 0, GCornerNone);
  }
}

// Brief tick confirming that a long-press registered (much shorter than vibes_short_pulse).
static void buzz(void) {
  static const uint32_t seg[] = { 40 };
  vibes_enqueue_custom_pattern((VibePattern){ .durations = seg, .num_segments = 1 });
}

static void hold_down(ButtonId id, uint8_t cmd) {
  s_held = id;
  if (s_icons) layer_mark_dirty(s_icons);
  send_cmd(cmd);
  buzz();
}
static void hold_release(ClickRecognizerRef r, void *c) {
  s_held = BUTTON_ID_BACK;
  if (s_icons) layer_mark_dirty(s_icons);
}

static void on_play(ClickRecognizerRef r, void *c) { send_cmd(CMD_PLAY_PAUSE); }
static void on_next(ClickRecognizerRef r, void *c) { send_cmd(CMD_NEXT); }
static void on_prev(ClickRecognizerRef r, void *c) { send_cmd(CMD_PREV); }
static void on_vol_up(ClickRecognizerRef r, void *c) { hold_down(BUTTON_ID_UP, CMD_VOL_UP); }
static void on_vol_down(ClickRecognizerRef r, void *c) { hold_down(BUTTON_ID_DOWN, CMD_VOL_DOWN); }
static void on_source(ClickRecognizerRef r, void *c) { send_cmd(CMD_NEXT_SOURCE); buzz(); }

static void click_config(void *ctx) {
  window_single_click_subscribe(BUTTON_ID_SELECT, on_play);
  window_single_click_subscribe(BUTTON_ID_UP, on_prev);
  window_single_click_subscribe(BUTTON_ID_DOWN, on_next);
  window_long_click_subscribe(BUTTON_ID_UP, LONG_PRESS_MS, on_vol_up, hold_release);
  window_long_click_subscribe(BUTTON_ID_DOWN, LONG_PRESS_MS, on_vol_down, hold_release);
  window_long_click_subscribe(BUTTON_ID_SELECT, LONG_PRESS_MS, on_source, NULL);
}

static TextLayer *make_text(Layer *parent, GRect r, const char *font, GTextAlignment a) {
  TextLayer *l = text_layer_create(r);
  text_layer_set_background_color(l, GColorClear);
  text_layer_set_text_color(l, GColorWhite);
  text_layer_set_font(l, fonts_get_system_font(font));
  text_layer_set_text_alignment(l, a);
  layer_add_child(parent, text_layer_get_layer(l));
  return l;
}

// The largest numeric font whose "00:00" fits in max_w; *size gets the text's measured size.
static const char *clock_font(int max_w, GSize *size) {
  static const char *const fonts[] = {
    FONT_KEY_ROBOTO_BOLD_SUBSET_49, FONT_KEY_LECO_42_NUMBERS, FONT_KEY_LECO_38_BOLD_NUMBERS,
    FONT_KEY_LECO_36_BOLD_NUMBERS, FONT_KEY_LECO_32_BOLD_NUMBERS,
  };
  for (unsigned i = 0; ; i++) {
    *size = graphics_text_layout_get_content_size("00:00", fonts_get_system_font(fonts[i]),
        GRect(0, 0, 1000, 200), GTextOverflowModeWordWrap, GTextAlignmentLeft);
    if (size->w <= max_w || i == ARRAY_LENGTH(fonts) - 1) return fonts[i];
  }
}

// Top half: app, artist, track, each bigger than the last. Bottom half: the clock.
static void window_load(Window *w) {
  Layer *root = window_get_root_layer(w);
  GRect b = layer_get_bounds(root);
  int m = PBL_IF_ROUND_ELSE(30, 6), width = b.size.w - 2 * m - PBL_IF_ROUND_ELSE(0, ICON_W);
  GTextAlignment al = PBL_IF_ROUND_ELSE(GTextAlignmentCenter, GTextAlignmentLeft);
  window_set_background_color(w, GColorBlack);

  // Font, and the height one line of it takes, for each row; a step up on the big (emery) screen.
  bool big = b.size.h >= 220;
  const char *f_src = big ? FONT_KEY_GOTHIC_18 : FONT_KEY_GOTHIC_14;
  const char *f_art = big ? FONT_KEY_GOTHIC_24 : FONT_KEY_GOTHIC_18;
  const char *f_ttl = big ? FONT_KEY_GOTHIC_28_BOLD : FONT_KEY_GOTHIC_24_BOLD;
  int h_src = big ? 20 : 16, h_art = big ? 26 : 20, h_ttl = big ? 30 : 26;

  int y = PBL_IF_ROUND_ELSE(12, 0);
  s_source = make_text(root, GRect(m, y, width, h_src + 4), f_src, al);
  y += h_src;
  s_artist = make_text(root, GRect(m, y, width, h_art + 4), f_art, al);
  y += h_art;
  s_title = make_text(root, GRect(m, y, width, 2 * h_ttl + 4), f_ttl, al);  // two lines
  y += 2 * h_ttl + 4;

  // Clock: as large as fits beside the icons, centred in what is left below the text.
  int time_x = PBL_IF_ROUND_ELSE(24, 0);
  int time_w = PBL_IF_ROUND_ELSE(b.size.w - 2 * 24, b.size.w - ICON_W - 4);
  int bottom = b.size.h - PBL_IF_ROUND_ELSE(20, 0);
  GSize ts;
  const char *f_time = clock_font(time_w, &ts);
  int time_y = y + (bottom - y - ts.h) / 2;
  if (time_y < y - 4) time_y = y - 4;
  s_time = make_text(root, GRect(time_x, time_y, time_w, ts.h + 8), f_time, GTextAlignmentCenter);

  s_icons = layer_create(GRect(b.size.w - ICON_W - PBL_IF_ROUND_ELSE(6, 2), 0, ICON_W, b.size.h));
  layer_set_update_proc(s_icons, icons_update);
  layer_add_child(root, s_icons);
  text_layer_set_text(s_source, "Music");
  text_layer_set_text(s_artist, "Waiting for phone...");  // until the first state arrives
  time_t now = time(NULL);
  show_clock(localtime(&now));
}

static void window_unload(Window *w) {
  layer_destroy(s_icons); s_icons = NULL;
  text_layer_destroy(s_source); text_layer_destroy(s_title);
  text_layer_destroy(s_artist); text_layer_destroy(s_time);
}

static void init(void) {
  s_window = window_create();
  window_set_click_config_provider(s_window, click_config);
  window_set_window_handlers(s_window, (WindowHandlers){ .load = window_load, .unload = window_unload });
  window_stack_push(s_window, true);
  app_message_register_inbox_received(inbox_received);
  app_message_open(app_message_inbox_size_maximum() > 512 ? 512 : app_message_inbox_size_maximum(), 32);
  tick_timer_service_subscribe(MINUTE_UNIT, tick);
  send_cmd(CMD_REFRESH);
}

int main(void) {
  init();
  app_event_loop();
  window_destroy(s_window);
}
