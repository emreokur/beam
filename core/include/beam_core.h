#ifndef BEAM_CORE_H
#define BEAM_CORE_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

void beam_core_free_string(char *ptr);
bool beam_core_init(const char *username, const char *home_dir, const char *db_path);

char *beam_core_load_full_state(void);
bool beam_core_save_config(const char *json);
bool beam_core_save_state(const char *json);

bool beam_core_set_catalog(const char *json);
char *beam_core_search_unified(
    const char *query,
    const char *filter,
    const char *disabled_ids_json,
    const char *frequencies_json,
    const char *timestamps_json,
    int32_t limit
);
char *beam_core_recent_files(int32_t limit);

void beam_core_index_paths(const char *paths_json);
char *beam_core_get_indexing_progress(void);
void beam_core_remove_indexed_path(const char *path);
void beam_core_clear_index(void);
void beam_core_upsert_file(const char *path, const char *name, bool is_folder, const char *parent_path);
void beam_core_remove_file(const char *path);
bool beam_core_has_indexed_content(void);

char *beam_core_evaluate_query(const char *query);
char *beam_core_parse_chromium_bookmarks(const char *home_dir);
char *beam_core_search_clipboard(const char *items_json, const char *query);
char *beam_core_search_emojis(
    const char *query,
    const char *skin_tone,
    const char *macos_version,
    const char *favorites_json
);
char *beam_core_get_languages(void);
char *beam_core_parse_processes(const char *ps_output, const char *query);

char *beam_core_generate_uuid(void);
char *beam_core_generate_nanoid(void);
char *beam_core_generate_lorem(void);
char *beam_core_format_json(const char *input);

#ifdef __cplusplus
}
#endif

#endif
