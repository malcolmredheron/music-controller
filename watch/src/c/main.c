#include <pebble.h>

// Keep in sync with PROTOCOL.md and android/.../PebbleBridge.kt.
enum {
  CMD_REFRESH = 0, CMD_PLAY_PAUSE = 1, CMD_NEXT = 2, CMD_PREV = 3,
  CMD_VOL_UP = 4, CMD_VOL_DOWN = 5, CMD_NEXT_SOURCE = 6,
};

#define STR_LEN 64

static Window *s_window;
static TextLayer *s_source, *s_title, *s_artist, *s_status;
static Layer *s_volume;
static char s_source_buf[STR_LEN], s_title_buf[STR_LEN], s_artist_buf[STR_LEN];
static bool s_playing;
static int s_volume_pct = -1;
static int s_pos, s_dur;  // seconds; phone sets them, tick_handler advances pos while playing
static char s_status_buf[40];
static Layer *s_progress;

static void send_cmd(uint8_t cmd) {
  DictionaryIterator *out;
  if (app_message_outbox_begin(&out) != APP_MSG_OK) return;
  dict_write_uint8(out, MESSAGE_KEY_COMMAND, cmd);
  app_message_outbox_send();
}

static void fmt_time(char *out, size_t n, int sec) {
  snprintf(out, n, "%d:%02d", sec / 60, sec % 60);
}

static void refresh_status(void) {
  if (!s_title_buf[0]) {
    text_layer_set_text(s_status, "Waiting for phone...");
  } else {
    char p[12], d[12];
    fmt_time(p, sizeof p, s_pos);
    if (s_dur > 0) {
      fmt_time(d, sizeof d, s_dur);
      snprintf(s_status_buf, sizeof s_status_buf, "%s %s / %s", s_playing ? "Playing" : "Paused", p, d);
    } else {
      snprintf(s_status_buf, sizeof s_status_buf, "%s %s", s_playing ? "Playing" : "Paused", p);
    }
    text_layer_set_text(s_status, s_status_buf);
  }
  layer_mark_dirty(s_volume);
  layer_mark_dirty(s_progress);
}

static void tick(struct tm *t, TimeUnits units) {
  if (!s_playing) return;
  if (s_dur == 0 || s_pos < s_dur) s_pos++;
  refresh_status();
}

static void progress_draw(Layer *layer, GContext *g) {
  GRect b = layer_get_bounds(layer);
  graphics_context_set_stroke_color(g, GColorWhite);
  graphics_draw_rect(g, b);
  if (s_dur > 0) {
    int w = b.size.w * (s_pos > s_dur ? s_dur : s_pos) / s_dur;
    graphics_context_set_fill_color(g, GColorWhite);
    graphics_fill_rect(g, GRect(0, 0, w, b.size.h), 0, GCornerNone);
  }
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
  if ((t = dict_find(it, MESSAGE_KEY_POSITION))) s_pos = t->value->int32;
  if ((t = dict_find(it, MESSAGE_KEY_DURATION))) s_dur = t->value->int32;
  refresh_status();
}

static void volume_draw(Layer *layer, GContext *g) {
  GRect b = layer_get_bounds(layer);
  graphics_context_set_stroke_color(g, GColorWhite);
  graphics_draw_rect(g, b);
  if (s_volume_pct >= 0) {
    graphics_context_set_fill_color(g, GColorWhite);
    graphics_fill_rect(g, GRect(0, 0, b.size.w * s_volume_pct / 100, b.size.h), 0, GCornerNone);
  }
}

static void on_play(ClickRecognizerRef r, void *c) { send_cmd(CMD_PLAY_PAUSE); }
static void on_next(ClickRecognizerRef r, void *c) { send_cmd(CMD_NEXT); }
static void on_prev(ClickRecognizerRef r, void *c) { send_cmd(CMD_PREV); }
static void on_vol_up(ClickRecognizerRef r, void *c) { send_cmd(CMD_VOL_UP); }
static void on_vol_down(ClickRecognizerRef r, void *c) { send_cmd(CMD_VOL_DOWN); }
static void on_source(ClickRecognizerRef r, void *c) { send_cmd(CMD_NEXT_SOURCE); }

static void click_config(void *ctx) {
  window_single_click_subscribe(BUTTON_ID_SELECT, on_play);
  window_single_click_subscribe(BUTTON_ID_UP, on_next);
  window_single_click_subscribe(BUTTON_ID_DOWN, on_prev);
  window_long_click_subscribe(BUTTON_ID_UP, 500, on_vol_up, NULL);
  window_long_click_subscribe(BUTTON_ID_DOWN, 500, on_vol_down, NULL);
  window_long_click_subscribe(BUTTON_ID_SELECT, 500, on_source, NULL);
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

static void window_load(Window *w) {
  Layer *root = window_get_root_layer(w);
  GRect b = layer_get_bounds(root);
  int m = PBL_IF_ROUND_ELSE(24, 6), width = b.size.w - 2 * m;
  GTextAlignment al = PBL_IF_ROUND_ELSE(GTextAlignmentCenter, GTextAlignmentLeft);
  window_set_background_color(w, GColorBlack);

  s_source = make_text(root, GRect(m, PBL_IF_ROUND_ELSE(14, 4), width, 20), FONT_KEY_GOTHIC_18, al);
  s_title = make_text(root, GRect(m, PBL_IF_ROUND_ELSE(32, 28), width, 62), FONT_KEY_GOTHIC_24_BOLD, al);
  s_artist = make_text(root, GRect(m, PBL_IF_ROUND_ELSE(88, 92), width, 24), FONT_KEY_GOTHIC_18, al);
  s_status = make_text(root, GRect(m, b.size.h - PBL_IF_ROUND_ELSE(54, 42), width, 20), FONT_KEY_GOTHIC_14, al);
  s_progress = layer_create(GRect(m, b.size.h - PBL_IF_ROUND_ELSE(62, 50), width, 5));
  layer_set_update_proc(s_progress, progress_draw);
  layer_add_child(root, s_progress);
  s_volume = layer_create(GRect(m, b.size.h - PBL_IF_ROUND_ELSE(34, 20), width, 8));
  layer_set_update_proc(s_volume, volume_draw);
  layer_add_child(root, s_volume);
  text_layer_set_text(s_source, "Music");
  refresh_status();
}

static void window_unload(Window *w) {
  text_layer_destroy(s_source); text_layer_destroy(s_title);
  text_layer_destroy(s_artist); text_layer_destroy(s_status);
  layer_destroy(s_volume);
  layer_destroy(s_progress);
}

static void init(void) {
  s_window = window_create();
  window_set_click_config_provider(s_window, click_config);
  window_set_window_handlers(s_window, (WindowHandlers){ .load = window_load, .unload = window_unload });
  window_stack_push(s_window, true);
  app_message_register_inbox_received(inbox_received);
  app_message_open(app_message_inbox_size_maximum() > 512 ? 512 : app_message_inbox_size_maximum(), 32);
  tick_timer_service_subscribe(SECOND_UNIT, tick);
  send_cmd(CMD_REFRESH);
}

int main(void) {
  init();
  app_event_loop();
  window_destroy(s_window);
}
